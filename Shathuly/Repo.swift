import Foundation
import WebKit

/// خطأُ نداءٍ للخادم — كـ`ApiError` في أندرويد.
struct ApiError: Error {
    let code: Int
    let message: String
    /// أخرجه الخادمُ من حسابه؟
    var signedOut: Bool { code == 401 }
    /// انقطاعُ شبكةٍ لا خطأُ خادم؟
    var offline: Bool { code == 0 }
}

/// نداءاتُ الخادم — بجلسة صفحة الموقع نفسِها (كعكتُها في مخزن WebKit)،
/// فلا دخولَ ثانٍ للشاشات الأصليّة.
enum Api {
    /// لا يُتبَع التحويل: فتحويلُ الخادم إلى صفحة الدخول معناه «انتهت الجلسة».
    private final class NoRedirect: NSObject, URLSessionTaskDelegate {
        func urlSession(
            _ session: URLSession, task: URLSessionTask,
            willPerformHTTPRedirection response: HTTPURLResponse,
            newRequest request: URLRequest,
            completionHandler: @escaping (URLRequest?) -> Void
        ) {
            completionHandler(nil)
        }
    }

    private static let session: URLSession = {
        let c = URLSessionConfiguration.default
        c.timeoutIntervalForRequest = 20
        c.httpCookieStorage = nil
        c.httpShouldSetCookies = false
        c.requestCachePolicy = .reloadIgnoringLocalCacheData
        return URLSession(configuration: c, delegate: NoRedirect(), delegateQueue: nil)
    }()

    @MainActor
    static func cookie() async -> String? {
        let all = await WKWebsiteDataStore.default().httpCookieStore.allCookies()
        let mine = all.filter { $0.domain.hasSuffix(Site.host) }
        guard mine.contains(where: { $0.name == Site.sessionCookie }) else { return nil }
        return mine.map { "\($0.name)=\($0.value)" }.joined(separator: "; ")
    }

    static func call(_ method: String, _ path: String, body: JSON? = nil, cookie: String?) async throws -> JSON {
        guard let url = URL(string: Site.origin + path) else { throw ApiError(code: 0, message: "لا اتّصال") }
        var req = URLRequest(url: url)
        req.httpMethod = method
        req.setValue("application/json", forHTTPHeaderField: "Accept")
        req.setValue("ShathulyNative " + Site.userAgentTag, forHTTPHeaderField: "User-Agent")
        if let cookie { req.setValue(cookie, forHTTPHeaderField: "Cookie") }
        if let body {
            req.httpBody = try? JSONSerialization.data(withJSONObject: body)
            req.setValue("application/json; charset=utf-8", forHTTPHeaderField: "Content-Type")
        }
        let data: Data
        let response: URLResponse
        do {
            (data, response) = try await session.data(for: req)
        } catch {
            throw ApiError(code: 0, message: "لا اتّصال")
        }
        let code = (response as? HTTPURLResponse)?.statusCode ?? 0
        let json = (try? JSONSerialization.jsonObject(with: data)) as? JSON
        guard (200...299).contains(code) else {
            if code == 401 || code == 403 || (300...399).contains(code) {
                throw ApiError(code: 401, message: "انتهت الجلسة")
            }
            let msg = json?.str("error") ?? ""
            throw ApiError(code: code, message: msg.isEmpty ? "تعذّر الاتّصال (\(code))" : msg)
        }
        return json ?? [:]
    }

    /// النداءُ مع الجوابِ خاماً — ليُحفظ كما هو في الجهاز.
    static func raw(_ path: String, cookie: String?) async throws -> (JSON, Data) {
        let json = try await call("GET", path, cookie: cookie)
        let data = (try? JSONSerialization.data(withJSONObject: json)) ?? Data()
        return (json, data)
    }
}

/// حالُ الشاشتين الأصليّتين — كـ`Repo.kt`: يُقرأ من الجهاز أوّلاً ثمّ يُحدَّث من الشبكة.
@MainActor
final class Repo: ObservableObject {
    @Published private(set) var snap: Snapshot? {
        didSet { Typeface.userScale = CGFloat(snap?.fontScale ?? 100) / 100 }
    }
    @Published private(set) var home: HomeData?
    @Published private(set) var refreshing = false
    @Published private(set) var lastError = ""
    /// يزيد مع كلّ تعليمٍ أو دمج — لتُعاد الشاشاتُ رسماً.
    @Published private(set) var tick = 0
    @Published private(set) var signedOut = false
    @Published var voting = ""

    let store = Store()
    private(set) var days = 14
    private var syncing = false

    init() {
        if Demo.on {
            store.merge(Demo.logs())
            snap = Snapshot.parse(Demo.bootstrap(), fetchedAt: Date())
            home = HomeData.parse(Demo.home())
            return
        }
        if let saved = store.doc("bootstrap"),
           let o = (try? JSONSerialization.jsonObject(with: saved.0)) as? JSON {
            snap = Snapshot.parse(o, fetchedAt: saved.1)
        }
        if let saved = store.doc("home"),
           let o = (try? JSONSerialization.jsonObject(with: saved.0)) as? JSON {
            home = HomeData.parse(o)
        }
    }

    var hasCache: Bool { snap != nil }

    private func failed(_ e: Error) {
        let err = (e as? ApiError) ?? ApiError(code: 0, message: "لا اتّصال")
        lastError = err.message
        if err.signedOut { signedOut = true }
    }

    // MARK: - الإقلاع

    func refresh(days: Int? = nil) async {
        if refreshing || Demo.on { return }
        if let days { self.days = days }
        refreshing = true
        defer { refreshing = false }
        let cookie = await Api.cookie()
        guard cookie != nil else {
            signedOut = true
            return
        }
        do {
            let at = Date()
            let (o, data) = try await Api.raw("/api/app/v1/bootstrap?days=\(self.days)", cookie: cookie)
            if let server = Clock.parse(o.str("server_time")) {
                Clock.skew = server.timeIntervalSince(at)
            }
            store.saveDoc("bootstrap", data)
            store.merge(LogRow.parseList(o.arr("logs")))
            store.merge(LogRow.parseList(o.arr("my_logs")))
            snap = Snapshot.parse(o, fetchedAt: at)
            lastError = ""
            signedOut = false
            tick += 1
            if store.pendingCount > 0 { await sync() }
            /* مواعيدُ الأذان من المواقيت الجديدة */
            let fresh = snap
            Task { await Prayers.reschedule(fresh) }
        } catch {
            failed(error)
        }
    }

    /// عند الرجوع إلى شاشةٍ أصليّة من صفحةٍ في الموقع (كصفحة الصلاة) — إن مضت نصفُ دقيقة.
    func refreshIfStale() async {
        guard let s = snap else { return }
        if Date().timeIntervalSince(s.fetchedAt) > 30 { await refreshAll() }
    }

    func refreshHome() async {
        if Demo.on { return }
        let cookie = await Api.cookie()
        guard cookie != nil else { return }
        do {
            let (o, data) = try await Api.raw("/api/app/v1/home", cookie: cookie)
            store.saveDoc("home", data)
            home = HomeData.parse(o)
        } catch {
            if let e = error as? ApiError, e.signedOut { signedOut = true }
        }
    }

    func refreshAll() async {
        async let a: Void = refresh()
        async let b: Void = refreshHome()
        _ = await (a, b)
    }

    /// بعد الدخول من صفحة الموقع.
    func signedIn() {
        signedOut = false
        Task { await refreshAll() }
    }

    /// بعد الخروج — يُمحى ما في الجهاز.
    func clear() {
        store.wipe()
        Khatmas.shared.forget()
        HomeWidgets.wipe()
        snap = nil
        home = nil
        majalis = nil
        members = nil
        library = nil
        conversations = nil
        rooms = nil
        lastError = ""
        tick += 1
    }

    // MARK: - التعليم

    func isDone(_ w: Wird, on date: String) -> Bool {
        store.logsOn(date)[w.id]?.done == true
    }

    /// يُكتب في الجهاز ثمّ تُعاد الشاشةُ في اللحظة — والإرسالُ وراءه.
    func toggle(_ w: Wird, date: String, done: Bool) {
        store.write(LogRow(
            awradId: w.id, date: date, done: done,
            count: done ? w.target : 0,
            updatedAt: Clock.stamp(), dirty: true
        ))
        tick += 1
        Task { await sync() }
    }

    /// ما عُلّم في أداة الشاشة الرئيسيّة — ما لم يُعلَّم هنا بعده.
    func absorb(_ rows: [LogRow]) {
        for r in rows {
            if let mine = store.logsOn(r.date)[r.awradId], mine.updatedAt >= r.updatedAt { continue }
            store.write(r)
        }
        tick += 1
    }

    func sync() async {
        if syncing || Demo.on { return }
        let rows = store.pending()
        if rows.isEmpty { return }
        syncing = true
        let cookie = await Api.cookie()
        let changes: [JSON] = rows.map {
            ["awrad_id": $0.awradId, "log_date": $0.date, "done": $0.done,
             "count_done": $0.count, "changed_at": $0.updatedAt]
        }
        do {
            let res = try await Api.call("POST", "/api/app/v1/awrad-logs", body: ["changes": changes], cookie: cookie)
            store.clearDirty(rows)
            store.merge(LogRow.parseList(res.arr("rows")))
            lastError = ""
            syncing = false
            tick += 1
            /* ما عُلّم في أثناء الإرسال يُرسل الآن — وعند النجاح وحده */
            if store.pendingCount > 0 { await sync() }
        } catch {
            syncing = false
            if let e = error as? ApiError, e.signedOut { signedOut = true }
            tick += 1
        }
    }

    // MARK: - الاستبيان

    func vote(_ poll: Poll, index: Int) async -> Bool {
        if poll.myAnswer == index || !voting.isEmpty { return true }
        voting = poll.id
        defer { voting = "" }
        let cookie = await Api.cookie()
        do {
            _ = try await Api.call("POST", "/api/app/v1/home", body: ["poll_id": poll.id, "option_index": index], cookie: cookie)
            await refreshHome()
            return true
        } catch {
            return false
        }
    }

    // MARK: - المجالس والأعضاء (المرحلة الرابعة)

    @Published private(set) var majalis: MajalisData?
    @Published private(set) var majalisError = ""
    private var majalisAt = Date.distantPast
    @Published private(set) var members: [MemberRow]?
    @Published private(set) var membersError = ""
    private var membersAt = Date.distantPast

    private func loadCached() {
        if majalis == nil, let saved = store.doc("majalis"),
           let o = (try? JSONSerialization.jsonObject(with: saved.0)) as? JSON {
            majalis = MajalisData.parse(o)
        }
        if members == nil, let saved = store.doc("members"),
           let o = (try? JSONSerialization.jsonObject(with: saved.0)) as? JSON {
            members = MemberRow.parseList(o)
        }
    }

    func refreshMajalis() async {
        loadCached()
        if Demo.on { majalis = MajalisData.parse(Demo.majalis()); return }
        let cookie = await Api.cookie()
        do {
            let (o, data) = try await Api.raw("/api/app/v1/majalis?limit=30", cookie: cookie)
            store.saveDoc("majalis", data)
            majalis = MajalisData.parse(o)
            majalisAt = Date()
            majalisError = ""
        } catch {
            majalisError = (error as? ApiError)?.message ?? "لا اتّصال"
            if let e = error as? ApiError, e.signedOut { signedOut = true }
        }
    }

    /// المجالسُ تُنشر في الأسبوع مرّاتٍ — فلا يُسأل الخادمُ في كلّ فتحةٍ للباب.
    func refreshMajalisIfStale() async {
        loadCached()
        if Date().timeIntervalSince(majalisAt) > 60 { await refreshMajalis() }
    }

    func refreshMembers() async {
        loadCached()
        if Demo.on { members = MemberRow.parseList(Demo.members()); return }
        let cookie = await Api.cookie()
        do {
            let (o, data) = try await Api.raw("/api/app/v1/members", cookie: cookie)
            store.saveDoc("members", data)
            members = MemberRow.parseList(o)
            membersAt = Date()
            membersError = ""
        } catch {
            membersError = (error as? ApiError)?.message ?? "لا اتّصال"
            if let e = error as? ApiError, e.signedOut { signedOut = true }
        }
    }

    func refreshMembersIfStale() async {
        loadCached()
        if Date().timeIntervalSince(membersAt) > 60 { await refreshMembers() }
    }

    // MARK: - المكتبة

    @Published private(set) var library: LibraryData?
    @Published private(set) var libraryError = ""
    private var libraryAt = Date.distantPast

    func refreshLibrary() async {
        if library == nil, let saved = store.doc("library"),
           let o = (try? JSONSerialization.jsonObject(with: saved.0)) as? JSON {
            library = LibraryData.parse(o)
        }
        if Demo.on { library = LibraryData.parse(Demo.library()); return }
        let cookie = await Api.cookie()
        do {
            let (o, data) = try await Api.raw("/api/app/v1/library", cookie: cookie)
            store.saveDoc("library", data)
            library = LibraryData.parse(o)
            libraryAt = Date()
            libraryError = ""
        } catch {
            libraryError = (error as? ApiError)?.message ?? "لا اتّصال"
            if let e = error as? ApiError, e.signedOut { signedOut = true }
        }
    }

    /// الكتبُ تُضاف في الشهر مرّاتٍ — فلا يُسأل الخادمُ في كلّ فتحةٍ للباب.
    func refreshLibraryIfStale() async {
        if library == nil || Date().timeIntervalSince(libraryAt) > 60 { await refreshLibrary() }
    }

    /// حفظُ مادّةٍ في المحفوظة أو إخراجُها — يظهر في الحال، ويُردّ إن أخفق.
    func setFavorite(_ id: String, _ on: Bool) async {
        guard var lib = library, let i = lib.items.firstIndex(where: { $0.id == id }) else { return }
        lib.items[i].favorite = on
        library = lib
        if Demo.on { return }
        let cookie = await Api.cookie()
        do {
            _ = try await Api.call("POST", "/api/app/v1/library", body: ["id": id, "favorite": on], cookie: cookie)
        } catch {
            if var back = library, let j = back.items.firstIndex(where: { $0.id == id }) {
                back.items[j].favorite = !on
                library = back
            }
        }
    }

    /// يُعدَّل سطرُ المادّة في الجهاز في الحال (موضعُ القراءة والفتحُ…) — والخادمُ يُخبَر وحدَه.
    func patchItem(_ id: String, _ change: (inout LibItem) -> Void) {
        guard var lib = library, let i = lib.items.firstIndex(where: { $0.id == id }) else { return }
        change(&lib.items[i])
        library = lib
    }

    func patchItems(_ change: (inout LibItem) -> Void) {
        guard var lib = library else { return }
        for i in lib.items.indices { change(&lib.items[i]) }
        library = lib
    }

    func dropItem(_ id: String) {
        guard var lib = library else { return }
        lib.items.removeAll { $0.id == id }
        library = lib
    }

    /// فُتحت المادّة: يُعدّ الفتحُ ويُقيَّد في «السجلّ».
    func opened(_ id: String) {
        patchItem(id) { $0.hits += 1; $0.openedAt = Date() }
        if Demo.on { return }
        Task { _ = try? await Net.send("POST", "/api/library/\(id)") }
    }

    // MARK: - المحادثات

    @Published private(set) var conversations: [Conversation]?
    @Published private(set) var rooms: [Room]?
    @Published private(set) var chatError = ""

    func refreshChat() async {
        if conversations == nil, let saved = store.doc("conversations"),
           let o = (try? JSONSerialization.jsonObject(with: saved.0)) as? JSON {
            conversations = Conversation.parseList(o)
        }
        if rooms == nil, let saved = store.doc("rooms"),
           let o = (try? JSONSerialization.jsonObject(with: saved.0)) as? JSON {
            rooms = Room.parseList(o)
        }
        if Demo.on {
            conversations = Conversation.parseList(Demo.conversations())
            rooms = Room.parseList(Demo.rooms())
            return
        }
        let cookie = await Api.cookie()
        let convs = try? await Api.raw("/api/chat/conversations", cookie: cookie)
        let rms = try? await Api.raw("/api/chat/rooms", cookie: cookie)
        if let convs {
            store.saveDoc("conversations", convs.1)
            conversations = Conversation.parseList(convs.0)
            chatError = ""
        } else if conversations == nil {
            chatError = "لا اتّصال"
        }
        if let rms {
            store.saveDoc("rooms", rms.1)
            rooms = Room.parseList(rms.0)
        }
    }

    // MARK: - ربطُ الحساب بجوجل (2.117)

    /// يُرسل رمزَ جوجل إلى `/api/me/oauth` — ويُرجِع رسالةَ الخطأ أو لا شيء.
    func linkGoogle(_ credential: String) async -> String? {
        let cookie = await Api.cookie()
        do {
            _ = try await Api.call("POST", "/api/me/oauth", body: ["provider": "google", "credential": credential], cookie: cookie)
            await refreshHome()
            return nil
        } catch {
            return (error as? ApiError)?.message ?? "تعذّر ربط الحساب"
        }
    }

    // MARK: - «أورادي الخاصّة»

    /// إضافةٌ أو تعديل — ويحتاج شبكة. ويُرجِع رسالةَ الخطأ أو لا شيء.
    func saveMine(id: String?, body: JSON) async -> String? {
        let cookie = await Api.cookie()
        do {
            _ = try await Api.call(id == nil ? "POST" : "PUT", id == nil ? "/api/me/awrad" : "/api/me/awrad/\(id!)", body: body, cookie: cookie)
            await refresh()
            return nil
        } catch {
            let e = (error as? ApiError) ?? ApiError(code: 0, message: "لا اتّصال")
            return e.offline ? "لا اتّصال — الإضافةُ والتعديلُ يحتاجان إنترنت، وما كتبتَه باقٍ" : e.message
        }
    }

    /// ترتيبُ «أورادي الخاصّة» بالأسهم.
    func orderMine(_ ids: [String]) async -> String? {
        do {
            _ = try await Api.call("PUT", "/api/me/awrad/order", body: ["ids": ids], cookie: await Api.cookie())
            await refresh()
            return nil
        } catch {
            let e = (error as? ApiError) ?? ApiError(code: 0, message: "لا اتّصال")
            return e.offline ? "لا اتّصال — الترتيبُ يحتاج إنترنت" : e.message
        }
    }

    func deleteMine(id: String) async -> String? {
        let cookie = await Api.cookie()
        do {
            _ = try await Api.call("DELETE", "/api/me/awrad/\(id)", cookie: cookie)
            await refresh()
            return nil
        } catch {
            let e = (error as? ApiError) ?? ApiError(code: 0, message: "لا اتّصال")
            return e.offline ? "لا اتّصال — الحذفُ يحتاج إنترنت" : e.message
        }
    }
}
