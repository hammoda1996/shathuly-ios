import SwiftUI
import PhotosUI
import QuickLook
import UIKit

// MARK: - النموذج — كـ`Message` في الموقع

struct ChatMsg: Identifiable, Equatable {
    let id: String
    let senderId: String
    let senderName: String
    let senderAvatar: String
    var content: String
    let createdAt: String
    let date: Date?
    var edited: Bool
    var deleted: Bool
    let replyTo: String
    let replySender: String
    let replyContent: String
    let replyDeleted: Bool
    let kind: String
    let audioUrl: String
    let audioMs: Int
    let imageUrl: String
    var fileUrl = ""
    var fileName = ""
    var fileSize = 0
    var forwarded = false
    var reactions: [Reaction] = []
    /// كتبها ولم يصل جوابُ الخادم بعد.
    var pending = false

    struct Reaction: Equatable {
        let e: String
        let u: String
    }

    var isVoice: Bool { kind == "voice" && !audioUrl.isEmpty && !deleted }
    var isImage: Bool { kind == "image" && !imageUrl.isEmpty && !deleted }
    var isFile: Bool { kind == "file" && !fileUrl.isEmpty && !deleted }
    /// صورةٌ بلا تعليقٍ ولا ردّ — تُجمع مع أخواتها.
    var plain: Bool { isImage && replyTo.isEmpty && (content.isEmpty || content == imageText) }

    static func parse(_ o: JSON) -> ChatMsg {
        ChatMsg(
            id: o.str("id"), senderId: o.str("sender_id"), senderName: o.str("sender_name"),
            senderAvatar: o.str("sender_avatar"), content: o.str("content"), createdAt: o.str("created_at"),
            date: Clock.parse(o.str("created_at")), edited: !o.str("edited_at").isEmpty,
            deleted: !o.str("deleted_at").isEmpty, replyTo: o.str("reply_to"),
            replySender: o.str("reply_sender_id"), replyContent: o.str("reply_content"),
            replyDeleted: o.bool("reply_deleted"), kind: o.str("kind").isEmpty ? "text" : o.str("kind"),
            audioUrl: o.str("audio_url"), audioMs: o.int("audio_ms"), imageUrl: o.str("image_url"),
            fileUrl: o.str("file_url"), fileName: o.str("file_name"), fileSize: o.int("file_size"),
            forwarded: o.bool("forwarded"), reactions: o.arr("reactions").map { Reaction(e: $0.str("e"), u: $0.str("u")) }
        )
    }
}

struct ChatPerson {
    let id: String
    let name: String
    let avatar: String
    let place: String
    let online: Bool
    let isAdmin: Bool
    var seen: Date? = nil
}

/// معرّفُ صاحب الجلسة — يُحفظ مع جلسته، فإن تغيّرت الجلسةُ سُئل الخادمُ من جديد.
enum Me {
    static func id() async -> String {
        let cookie = await Api.cookie() ?? ""
        let d = UserDefaults.standard
        if !cookie.isEmpty, d.string(forKey: "me.cookie") == cookie, let id = d.string(forKey: "me.id"), !id.isEmpty {
            return id
        }
        guard let o = try? await Net.get("/api/me"), let u = o.obj("user") else { return "" }
        d.set(cookie, forKey: "me.cookie")
        d.set(u.str("id"), forKey: "me.id")
        return u.str("id")
    }
}

/// مهلةُ تعديل الرسالة وحذفها — ربعُ ساعة، والخادمُ يحكم بها أيضاً.
private let editWindow: TimeInterval = 15 * 60

// MARK: - حالُ المحادثة: الجلبُ والبثُّ اللحظيّ والأفعال

@MainActor
final class ThreadModel: ObservableObject {
    let id: String
    @Published var messages: [ChatMsg] = []
    @Published var people: [String: ChatPerson] = [:]
    @Published var isRoom = false
    @Published var title = "محادثة"
    @Published var avatar = ""
    @Published var typers: [String: (state: String, at: Date)] = [:]
    @Published var muted = false
    @Published var saved = Set<String>()
    @Published var hasMore = false
    @Published var older = false
    @Published var unreadFrom = ""
    @Published var uploads: [String] = []
    @Published var otherId = ""
    @Published var delivered: Date?
    @Published var read: Date?
    @Published var pinned: ChatMsg?
    @Published var canPin = false
    @Published var blockedByMe = false
    @Published var blockedMe = false
    @Published var loaded = false
    @Published var error = ""
    var me = ""
    private var blockedIds = Set<String>()
    private var lastAt = ""
    private var since = ""
    private var live: Task<Void, Never>?
    private var poll: Task<Void, Never>?

    private static let page = 60
    /// أسماءُ أهلها بعد «@» — لتلوين الذكر.
    private(set) var names: NSRegularExpression?
    private(set) var myName = ""

    init(id: String) { self.id = id }

    func load() async {
        if Demo.on {
            me = "me"
            apply(Demo.thread(), full: true)
            loaded = true
            return
        }
        if me.isEmpty { me = await Me.id() }
        do {
            let o = try await Net.get("/api/chat/\(id)?limit=\(Self.page)")
            apply(o, full: true)
            if let at = Clock.parse(o.str("my_read_at")) {
                unreadFrom = messages.first { $0.senderId != me && ($0.date ?? .distantPast) > at }?.id ?? ""
            }
            loaded = true
            error = ""
        } catch {
            if !loaded { self.error = Net.message(error) }
        }
    }

    private func apply(_ o: JSON, full: Bool) {
        if full {
            var map: [String: ChatPerson] = [:]
            for m in o.arr("members") {
                map[m.str("id")] = ChatPerson(
                    id: m.str("id"), name: m.str("full_name"), avatar: m.str("avatar_url"),
                    place: [m.str("city"), m.str("country")].filter { !$0.isEmpty }.joined(separator: "، "),
                    online: m.bool("online"), isAdmin: m.bool("is_admin"), seen: Clock.parse(m.str("last_seen"))
                )
            }
            people = map
            let conv = o.obj("conversation") ?? [:]
            isRoom = conv.str("type") == "room"
            if isRoom {
                otherId = ""
                title = conv.str("title").isEmpty ? "غرفة" : conv.str("title")
                avatar = conv.str("avatar_url")
            } else {
                let other = map.values.first { $0.id != me }
                otherId = other?.id ?? ""
                title = other?.name ?? "عضو"
                avatar = other?.avatar ?? ""
            }
            canPin = o.bool("can_pin")
            muted = o.bool("muted")
            saved = Set(o.strings("saved_ids"))
            hasMore = o.bool("has_more")
            learnNames()
            blockedIds = Set(o.strings("blocked_ids"))
            if let b = o.obj("block") {
                blockedByMe = b.bool("mine")
                blockedMe = b.bool("theirs")
            }
            messages = o.arr("messages").map(ChatMsg.parse).filter { !blockedIds.contains($0.senderId) }
        } else {
            for m in o.arr("messages").map(ChatMsg.parse) { add(m) }
            for m in o.arr("changed").map(ChatMsg.parse) { replace(m) }
        }
        lastAt = messages.last?.createdAt ?? lastAt
        if !o.str("server_time").isEmpty { since = o.str("server_time") }
        if let r = o.obj("receipts") { mergeReceipts(r) }
        if o["pinned"] != nil {
            pinned = o.obj("pinned").map(ChatMsg.parse)
        }
    }

    func add(_ m: ChatMsg) {
        if blockedIds.contains(m.senderId) { return }
        if messages.contains(where: { $0.id == m.id }) { return }
        /* سبق البثُّ جوابَ الإرسال — فتحلّ محلَّ المعلَّقة */
        if m.senderId == me, let i = messages.firstIndex(where: { $0.pending && $0.content == m.content }) { messages.remove(at: i) }
        typers[m.senderId] = nil
        messages.append(m)
        if m.createdAt > lastAt { lastAt = m.createdAt }
    }

    func replace(_ m: ChatMsg) {
        if let i = messages.firstIndex(where: { $0.id == m.id }) { messages[i] = m }
    }

    private func mergeReceipts(_ r: JSON) {
        if let d = Clock.parse(r.str("delivered_at")), d > (delivered ?? .distantPast) { delivered = d }
        if let d = Clock.parse(r.str("read_at")), d > (read ?? .distantPast) { read = d }
    }

    private func learnNames() {
        let clean: (String) -> String = { $0.split(whereSeparator: \.isWhitespace).joined(separator: " ") }
        myName = clean(people[me]?.name ?? "")
        let l = Set(people.values.map { clean($0.name) }).filter { $0.count >= 2 }.sorted { $0.count > $1.count }
        names = l.isEmpty ? nil : try? NSRegularExpression(
            pattern: "(^|[\\s(«\"'])(@(?:" + l.map(NSRegularExpression.escapedPattern(for:)).joined(separator: "|") + "))(?=$|[\\s.,،؛:!؟?)\\]\"'»])")
    }

    /// ما تحت الاسم — وأخضرُ هو؟
    var under: (text: String, live: Bool) {
        let who = typers.filter { $0.key != me && people[$0.key] != nil }
        if let one = who.first {
            let rec = who.values.contains { $0.state == "recording" }
            if !isRoom { return (rec ? "يسجّل رسالةً صوتيّة…" : "يكتب…", true) }
            if who.count > 1 { return ("\(arNum(who.count)) يكتبون", true) }
            let first = people[one.key]?.name.split(separator: " ").first.map(String.init) ?? ""
            return ("\(first) \(rec ? "يسجّل…" : "يكتب…")", true)
        }
        if isRoom { return (people.isEmpty ? "" : "\(arNum(people.count)) عضو", false) }
        guard let o = people[otherId] else { return ("", false) }
        if o.online { return ("متّصل الآن", true) }
        return (o.seen.map(Clock.lastSeen) ?? o.place, false)
    }

    /// صفحةٌ أقدم — ويُرجع: أجاء شيء؟
    func loadOlder() async -> Bool {
        guard hasMore, !older, let top = messages.first else { return false }
        older = true
        defer { older = false }
        let at = top.createdAt.addingPercentEncoding(withAllowedCharacters: .alphanumerics) ?? ""
        guard let o = try? await Net.get("/api/chat/\(id)?before=\(at)&limit=\(Self.page)") else { return false }
        let had = Set(messages.map(\.id))
        let rows = o.arr("messages").map(ChatMsg.parse).filter { !had.contains($0.id) && !blockedIds.contains($0.senderId) }
        hasMore = o.bool("has_more")
        messages = rows + messages
        return !rows.isEmpty
    }

    // MARK: البثّ

    func start() {
        stop()
        if Demo.on { return }
        live = Task { [weak self] in await self?.stream() }
        poll = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(nanoseconds: 12_000_000_000)
                if Task.isCancelled { return }
                await self?.refresh()
            }
        }
    }

    func stop() {
        live?.cancel()
        poll?.cancel()
        live = nil
        poll = nil
    }

    func refresh() async {
        var q: [String] = []
        let enc: (String) -> String = { $0.addingPercentEncoding(withAllowedCharacters: .alphanumerics) ?? $0 }
        if !lastAt.isEmpty { q.append("after=" + enc(lastAt)) }
        if !since.isEmpty { q.append("since=" + enc(since)) }
        guard !q.isEmpty, let o = try? await Net.get("/api/chat/\(id)?" + q.joined(separator: "&")) else { return }
        apply(o, full: false)
    }

    private func stream() async {
        while !Task.isCancelled {
            if let url = URL(string: Site.origin + "/api/chat/\(id)/stream") {
                var req = URLRequest(url: url)
                req.timeoutInterval = 3600
                req.setValue("text/event-stream", forHTTPHeaderField: "Accept")
                if let c = await Api.cookie() { req.setValue(c, forHTTPHeaderField: "Cookie") }
                do {
                    let (bytes, resp) = try await URLSession.shared.bytes(for: req)
                    if (resp as? HTTPURLResponse)?.statusCode == 200 {
                        var event = "message"
                        for try await line in bytes.lines {
                            if Task.isCancelled { return }
                            if line.hasPrefix("event:") {
                                event = line.dropFirst(6).trimmingCharacters(in: .whitespaces)
                            } else if line.hasPrefix("data:") {
                                let data = line.dropFirst(5).trimmingCharacters(in: .whitespaces)
                                handle(event, data)
                                event = "message"
                            }
                        }
                    }
                } catch {}
            }
            try? await Task.sleep(nanoseconds: 4_000_000_000)
        }
    }

    private func handle(_ event: String, _ data: String) {
        guard let d = data.data(using: .utf8),
              let o = (try? JSONSerialization.jsonObject(with: d)) as? JSON else { return }
        switch event {
        case "message":
            let m = ChatMsg.parse(o)
            add(m)
            if m.senderId != me { markRead() }
        case "update":
            replace(ChatMsg.parse(o))
        case "typing":
            let who = o.str("user_id"), state = o.str("state")
            guard who != me else { return }
            if state == "idle" { typers[who] = nil } else {
                let at = Date()
                typers[who] = (state, at)
                Task { [weak self] in
                    try? await Task.sleep(nanoseconds: 6_000_000_000)
                    if self?.typers[who]?.at == at { self?.typers[who] = nil }
                }
            }
        case "receipt":
            if o.str("user_id") != me { mergeReceipts(o) }
        default:
            break
        }
    }

    func markRead() {
        let cid = self.id
        Task { _ = try? await Net.send("POST", "/api/chat/\(cid)/read") }
    }

    // MARK: الأفعال — وكلٌّ يُرجع رسالةَ الخطأ أو لا شيء

    func send(_ text: String, replyTo: String?) async -> String? {
        var body: JSON = ["content": text]
        if let replyTo { body["reply_to"] = replyTo }
        /* تظهر في الحال بساعة، ثمّ تحلّ محلَّها رسالةُ الخادم */
        let orig = messages.first { $0.id == replyTo }
        let local = "local:" + UUID().uuidString
        messages.append(ChatMsg(
            id: local, senderId: me, senderName: "", senderAvatar: "", content: text, createdAt: Clock.stamp(), date: Clock.now(),
            edited: false, deleted: false, replyTo: replyTo ?? "", replySender: orig?.senderId ?? "", replyContent: orig?.content ?? "",
            replyDeleted: false, kind: "text", audioUrl: "", audioMs: 0, imageUrl: "", pending: true
        ))
        defer { messages.removeAll { $0.id == local } }
        do {
            let o = try await Net.send("POST", "/api/chat/\(id)", body)
            if let m = o.obj("message") { add(ChatMsg.parse(m)) }
            return nil
        } catch {
            return Net.message(error)
        }
    }

    /// تسجيلٌ أو صورةٌ أو ملفّ — جسمُ الطلب هو الملفُّ نفسُه.
    func upload(_ label: String, _ data: Data, mime: String, _ q: [String: String], replyTo: String?) async -> String? {
        var c = URLComponents(string: Site.origin + "/api/chat/" + id)
        var items = q
        if let replyTo { items["reply_to"] = replyTo }
        c?.queryItems = items.filter { !$0.value.isEmpty }.map { URLQueryItem(name: $0.key, value: $0.value) }
        /* «+» تبقى كما هي في الرابط فيقرؤها الخادمُ فراغاً */
        let encoded = c?.percentEncodedQuery?.replacingOccurrences(of: "+", with: "%2B")
        c?.percentEncodedQuery = encoded
        guard let url = c?.url else { return "تعذّر الإرسال" }
        uploads.append(label)
        defer { if let i = uploads.firstIndex(of: label) { uploads.remove(at: i) } }
        var req = URLRequest(url: url)
        req.httpMethod = "POST"
        req.timeoutInterval = 90
        req.setValue(mime, forHTTPHeaderField: "Content-Type")
        req.setValue("application/json", forHTTPHeaderField: "Accept")
        req.setValue("ShathulyNative " + Site.userAgentTag, forHTTPHeaderField: "User-Agent")
        if let cookie = await Api.cookie() { req.setValue(cookie, forHTTPHeaderField: "Cookie") }
        guard let (d, r) = try? await URLSession.shared.upload(for: req, from: data) else { return "لا اتّصال — لم يُرسل" }
        let o = ((try? JSONSerialization.jsonObject(with: d)) as? JSON) ?? [:]
        guard (200..<300).contains((r as? HTTPURLResponse)?.statusCode ?? 0) else { return o.str("error").isEmpty ? "تعذّر الإرسال" : o.str("error") }
        if let m = o.obj("message") { add(ChatMsg.parse(m)) }
        return nil
    }

    func react(_ m: ChatMsg, _ e: String) async -> String? {
        var x = m
        x.reactions = m.reactions.filter { $0.u != me } + (e.isEmpty ? [] : [ChatMsg.Reaction(e: e, u: me)])
        replace(x)
        do {
            let o = try await Net.send("POST", "/api/chat/\(id)/messages/\(m.id)/react", ["emoji": e.isEmpty ? NSNull() as Any : e as Any])
            if let got = o.obj("message") { replace(ChatMsg.parse(got)) }
            return nil
        } catch {
            replace(m)
            return Net.message(error)
        }
    }

    func keep(_ mid: String, _ on: Bool) async -> String {
        do {
            if on {
                _ = try await Net.send("POST", "/api/chat/saved", ["message_id": mid])
                saved.insert(mid)
                return "حُفظت الرسالة — تجدها في «المحفوظة» من قائمة المحادثة"
            }
            _ = try await Net.send("DELETE", "/api/chat/saved?message_id=\(mid)")
            saved.remove(mid)
            return "رُفعت من المحفوظة"
        } catch { return Net.message(error) }
    }

    func mute(_ on: Bool) async -> String {
        do {
            _ = try await Net.send("PATCH", "/api/chat/\(id)/prefs", ["muted": on])
            muted = on
            return on ? "كُتمت إشعاراتُ هذه المحادثة" : "عادت إشعاراتُ هذه المحادثة"
        } catch { return Net.message(error) }
    }

    func erase() async -> String? {
        do {
            _ = try await Net.send("DELETE", "/api/chat/\(id)")
            messages = []
            hasMore = false
            return nil
        } catch { return Net.message(error) }
    }

    private var pinged = Date.distantPast
    /// «يكتب…» — كلَّ ثلاث ثوانٍ ما دام يكتب.
    func ping(_ state: String) {
        if Demo.on { return }
        if state == "idle" {
            if pinged == .distantPast { return }
            pinged = .distantPast
        } else {
            guard Date().timeIntervalSince(pinged) > 3 else { return }
            pinged = Date()
        }
        let cid = id
        Task { _ = try? await Net.send("POST", "/api/chat/\(cid)/typing", ["state": state]) }
    }

    func edit(_ m: ChatMsg, _ text: String) async -> String? {
        do {
            let o = try await Net.send("PATCH", "/api/chat/\(id)/messages/\(m.id)", ["content": text])
            if let x = o.obj("message") { replace(ChatMsg.parse(x)) }
            return nil
        } catch {
            return Net.message(error)
        }
    }

    func delete(_ m: ChatMsg) async -> String? {
        do {
            let o = try await Net.send("DELETE", "/api/chat/\(id)/messages/\(m.id)")
            if let x = o.obj("message") { replace(ChatMsg.parse(x)) }
            return nil
        } catch {
            return Net.message(error)
        }
    }

    func pin(_ m: ChatMsg?) async -> String? {
        do {
            if let m {
                _ = try await Net.send("POST", "/api/chat/\(id)/pin", ["message_id": m.id])
            } else {
                _ = try await Net.send("DELETE", "/api/chat/\(id)/pin")
            }
            pinned = m
            return nil
        } catch {
            return Net.message(error)
        }
    }

    func report(_ m: ChatMsg, reason: String) async -> String {
        do {
            let o = try await Net.send("POST", "/api/chat/\(id)/messages/\(m.id)/report", ["reason": reason])
            return o.bool("again") ? "سبق أن أبلغتَ عن هذه الرسالة" : "وصل بلاغك إلى المشرفين — جزاك الله خيراً"
        } catch {
            return Net.message(error)
        }
    }

    func block(_ userId: String) async -> String {
        do {
            _ = try await Net.send("POST", "/api/me/blocks", ["user_id": userId])
            blockedIds.insert(userId)
            if userId == otherId {
                blockedByMe = true
            } else {
                messages.removeAll { $0.senderId == userId }
            }
            return "حُظر \(people[userId]?.name ?? "العضو")"
        } catch {
            return Net.message(error)
        }
    }

    func unblock() async -> String {
        do {
            _ = try await Net.send("DELETE", "/api/me/blocks?user_id=\(otherId)")
            blockedIds.remove(otherId)
            blockedByMe = false
            return "أُلغي الحظر"
        } catch {
            return Net.message(error)
        }
    }

    func name(_ id: String) -> String {
        if id == me { return "أنت" }
        return people[id]?.name ?? "عضو"
    }
}

// MARK: - الشاشة

/// داخلُ المحادثة أصليّاً — كـ`ChatScreen.kt`: الرسائلُ تصل لحظةَ إرسالها، والردُّ بالسحب، والتفاعلُ
/// والتحويلُ والحفظُ والتثبيت، والصوتُ والصورُ والملفّات، والبحثُ، والإبلاغُ والحظر.
struct ChatView: View {
    @EnvironmentObject private var shell: Shell
    @EnvironmentObject private var repo: Repo
    @Environment(\.palette) private var p
    @Environment(\.scenePhase) private var phase
    @StateObject private var model: ThreadModel
    @StateObject private var deck = VoiceDeck()

    @State private var text = ""
    @State private var replyTo: ChatMsg?
    @State private var editing: ChatMsg?
    @State private var note = ""
    @State private var fault = ""
    @State private var reportFor: ChatMsg?
    @State private var reason = ""
    @State private var ask: Ask?
    @State private var pop: Pop?
    /// ما يُفعل بعد أن تُغلق النافذة (فلا تُفتح نافذتان معاً).
    @State private var after: (() -> Void)?
    @State private var searching = false
    @State private var term = ""
    @State private var found: [Hit]?
    @State private var atEnd = true
    @State private var landed = false
    @State private var fresh = 0
    @State private var flash = ""
    @State private var target = ""
    @State private var photoOn = false
    @State private var photo: PhotosPickerItem?
    @State private var fileOn = false
    @State private var preview: URL?
    @FocusState private var typing: Bool
    @FocusState private var seeking: Bool

    @MainActor
    init(conversationId: String) {
        _model = StateObject(wrappedValue: ThreadModel(id: conversationId))
    }

    private static let reactions = ["👍", "❤️", "🤲", "🌹", "😊", "✅"]

    private enum Ask {
        case block(String), delete(ChatMsg), erase
    }

    private enum Pop: Identifiable {
        case menu(ChatMsg), forward(ChatMsg), saved, members, image(URL)
        var id: String {
            switch self {
            case .menu(let m): return "m" + m.id
            case .forward(let m): return "f" + m.id
            case .saved: return "saved"
            case .members: return "members"
            case .image(let u): return u.absoluteString
            }
        }
    }

    struct Hit: Identifiable {
        let id: String
        let name: String
        let day: String
        let content: String

        static func parse(_ o: JSON, me: String) -> Hit {
            Hit(id: o.str("id"), name: o.str("sender_id") == me ? "أنت" : o.str("sender_name").isEmpty ? "عضو" : o.str("sender_name"),
                day: Clock.parse(o.str("created_at")).map { Clock.pretty(Clock.day($0)) } ?? "", content: o.str("content"))
        }
    }

    private var isAdmin: Bool { shell.isAdmin || repo.snap?.isAdmin == true }
    private var known: Conversation? { repo.conversations?.first { $0.id == model.id } }
    private var isRoom: Bool { model.loaded ? model.isRoom : known?.isRoom ?? false }
    private var title: String { model.loaded ? model.title : known?.name ?? "محادثة" }
    private var blocked: Bool { !model.isRoom && (model.blockedByMe || model.blockedMe) }
    private var canVoice: Bool { isAdmin || repo.snap?.canCreateRooms == true }

    var body: some View {
        VStack(spacing: 0) {
            header
            if searching { searchBar }
            if let pin = model.pinned, !pin.deleted { pinBar(pin) }
            ZStack(alignment: .top) {
                if model.loaded { list } else {
                    Text(model.error.isEmpty ? "جارٍ الجلب…" : model.error).font(.app(size: 14)).foregroundColor(p.b600)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                }
                if searching && term.trimmingCharacters(in: .whitespaces).count >= 2 { results }
            }
            if !fault.isEmpty { strip(fault, p.errFg, p.errBg).onTapGesture { fault = "" } }
            if !note.isEmpty { strip(note, p.b700, p.b50) }
            foot
        }
        .background(PageBg())
        .environmentObject(deck)
        .task {
            if !model.loaded { await model.load() }
            model.start()
            await repo.refreshChat()
        }
        .task(id: term) { await find() }
        .onDisappear {
            model.ping("idle")
            model.stop()
            deck.stop()
            Task { await repo.refreshChat() }
        }
        .onChange(of: phase) { now in
            if now == .active {
                Task {
                    if model.loaded { await model.refresh(); model.markRead() } else { await model.load() }
                }
                model.start()
            } else {
                model.stop()
                deck.pause()
            }
        }
        .sheet(item: $pop, onDismiss: { let go = after; after = nil; go?() }) { x in
            window(x).environment(\.palette, p)
        }
        .alert("إبلاغ عن الرسالة", isPresented: Binding(get: { reportFor != nil }, set: { if !$0 { reportFor = nil } })) {
            TextField("السبب (اختياريّ)", text: $reason)
            Button("إبلاغ") { if let m = reportFor { report(m) } }
            Button("إلغاء", role: .cancel) { reason = "" }
        } message: {
            Text("يصل البلاغ إلى المشرفين فينظرون في الرسالة. اكتب السبب إن شئت:")
        }
        .confirmationDialog(question, isPresented: Binding(get: { ask != nil }, set: { if !$0 { ask = nil } }), titleVisibility: .visible) {
            Button(yes, role: .destructive) { if let a = ask { answer(a) } }
            Button("إلغاء", role: .cancel) {}
        }
        .photosPicker(isPresented: $photoOn, selection: $photo, matching: .images)
        .onChange(of: photo) { x in if let x { photo = nil; sendImage(x) } }
        .fileImporter(isPresented: $fileOn, allowedContentTypes: [.pdf]) { r in if case .success(let u) = r { sendFile(u) } }
        .quickLookPreview($preview)
    }

    private func strip(_ t: String, _ fg: Color, _ bg: Color) -> some View {
        Text(t).font(.app(size: 13)).foregroundColor(fg).multilineTextAlignment(.center)
            .frame(maxWidth: .infinity).padding(.horizontal, 16).padding(.vertical, 7).background(bg)
    }

    // MARK: الرأس

    private var header: some View {
        let under = model.under
        return HStack(spacing: 0) {
            GlyphButton(Ic.prev, "رجوع إلى المحادثات", size: 24, box: 40) { shell.go("/chat") }
            Button(action: about) {
                HStack(spacing: 10) {
                    if isRoom { RoomFace(url: model.loaded ? model.avatar : known?.avatar ?? "", size: 40) } else {
                        Face(name: title, url: model.loaded ? model.avatar : known?.otherAvatar ?? "", size: 40)
                    }
                    VStack(alignment: .leading, spacing: 0) {
                        Text(title).font(.app(size: 15.5, weight: .bold)).foregroundColor(p.b800).lineLimit(1)
                        if !under.text.isEmpty { Text(under.text).font(.app(size: 12)).foregroundColor(under.live ? p.live : p.b600).lineLimit(1) }
                    }
                    .lead()
                }
                .padding(.vertical, 4).padding(.horizontal, 4).contentShape(Rectangle())
            }
            .buttonStyle(Pressable())
            .accessibilityLabel(isRoom ? "أعضاء \(title)" : "صفحة \(title)")
            GlyphButton(Ic.search, "البحث في المحادثة", size: 20, box: 40, bg: searching ? p.b50 : .clear, radius: 20) { search(!searching) }
            Menu { headMenu } label: { Glyph(Ci.more, 20, p.b700).frame(width: 40, height: 40).tapArea(2) }
                .accessibilityLabel("خيارات المحادثة")
        }
        .padding(.horizontal, 4).frame(minHeight: 60)
        .background(p.surface)
        .overlay(alignment: .bottom) { Hr(color: p.sand200.opacity(0.7)) }
    }

    private func about() {
        if model.isRoom { pop = .members } else if !model.otherId.isEmpty { shell.go("/members/\(model.otherId)") }
    }

    @ViewBuilder
    private var headMenu: some View {
        Button(action: about) { Label(isRoom ? "أعضاء الغرفة" : "صفحة العضو", systemImage: isRoom ? "person.2" : "person") }
        Button { search(true) } label: { Label("البحث في المحادثة", systemImage: "magnifyingglass") }
        Button { pop = .saved } label: { Label("الرسائل المحفوظة", systemImage: "bookmark") }
        Button { let on = !model.muted; Task { say(await model.mute(on)) } } label: {
            Label(model.muted ? "إلغاء كتم الإشعارات" : "كتم الإشعارات", systemImage: model.muted ? "bell" : "bell.slash")
        }
        if !model.otherId.isEmpty && model.people[model.otherId]?.isAdmin != true {
            if model.blockedByMe {
                Button { Task { say(await model.unblock()) } } label: { Label("إلغاء حظر العضو", systemImage: "nosign") }
            } else {
                Button(role: .destructive) { ask = .block(model.otherId) } label: { Label("حظر العضو", systemImage: "nosign") }
            }
        }
        if isRoom ? model.canPin : isAdmin {
            Button(role: .destructive) { ask = .erase } label: { Label("مسح سجلّ المحادثة", systemImage: "eraser") }
        }
    }

    private func pinBar(_ m: ChatMsg) -> some View {
        HStack(spacing: 8) {
            Glyph(Ci.pin, 16, p.gold600)
            Button { target = m.id } label: {
                (Text("مثبّتة: ").bold().foregroundColor(p.gold600) + Text(m.content.replacingOccurrences(of: "\n", with: " ")).foregroundColor(p.b800))
                    .font(.app(size: 13)).lineLimit(1).lead().contentShape(Rectangle())
            }
            .buttonStyle(Pressable())
            if model.canPin { GlyphButton(Ic.close, "إلغاء التثبيت", size: 16, box: 36, color: p.b600) { pin(nil) } }
        }
        .padding(.leading, 12).padding(.trailing, 4).frame(minHeight: 44)
        .background(p.gold500.opacity(0.08)).background(p.surface)
    }

    // MARK: البحث فيها

    private func search(_ on: Bool) {
        searching = on
        term = ""
        found = nil
        seeking = on
    }

    private var searchBar: some View {
        HStack(spacing: 8) {
            Glyph(Ic.search, 16, p.b600)
            TextField("ابحث في رسائل هذه المحادثة...", text: $term).font(.app(size: 16)).foregroundColor(p.b800)
                .focused($seeking).submitLabel(.search).autocorrectionDisabled()
            GlyphButton(Ic.close, "إغلاق البحث", size: 16, box: 36, color: p.b600) { search(false) }
        }
        .padding(.leading, 12).padding(.trailing, 2).frame(height: 40)
        .background(RoundedRectangle(cornerRadius: 12).fill(p.sand50))
        .padding(.horizontal, 8).padding(.vertical, 6)
        .background(p.surface)
        .overlay(alignment: .bottom) { Hr(color: p.sand200.opacity(0.7)) }
    }

    private func find() async {
        found = nil
        let q = term.trimmingCharacters(in: .whitespaces)
        guard q.count >= 2 else { return }
        try? await Task.sleep(nanoseconds: 350_000_000)
        if Task.isCancelled { return }
        let enc = q.addingPercentEncoding(withAllowedCharacters: .alphanumerics) ?? ""
        let o = try? await Net.get("/api/chat/\(model.id)/search?q=" + enc)
        if Task.isCancelled { return }
        found = (o?.arr("results") ?? []).map { Hit.parse($0, me: model.me) }
    }

    private var results: some View {
        ScrollView {
            LazyVStack(spacing: 0) {
                if let found {
                    ForEach(found) { h in
                        HitRow(h: h, size: 13, lines: 2) {
                            search(false)
                            target = h.id
                        }
                    }
                    if found.isEmpty { Text("لا رسائل فيها «\(term)»").font(.app(size: 14)).foregroundColor(p.b600).padding(12) }
                } else { Text("جارٍ البحث…").font(.app(size: 14)).foregroundColor(p.b600).padding(12) }
            }
            .padding(.horizontal, 8).padding(.vertical, 4)
        }
        .frame(maxHeight: 340).fixedSize(horizontal: false, vertical: true)
        .background(p.surface.shadow(.drop(color: p.shadow, radius: 4, y: 3)))
    }

    // MARK: الرسائل

    private enum Line: Identifiable {
        case day(String), unread, bubble(BubbleData)
        var id: String {
            switch self {
            case .day(let d): return "day" + d
            case .unread: return "unread"
            case .bubble(let b): return b.m.id
            }
        }
    }

    /// السطور: فاصلُ اليوم وفاصلُ غير المقروء والفقاعاتُ مجموعةً، والصورُ المتتابعةُ معاً.
    private var lines: [Line] {
        let rows = model.messages
        var byId: [String: ChatMsg] = [:]
        for m in rows { byId[m.id] = m }
        func at(_ m: ChatMsg) -> Date { m.date ?? .distantPast }
        func day(_ m: ChatMsg) -> String { m.date.map(Clock.day) ?? "" }
        var out: [Line] = [], today = "", i = 0
        while i < rows.count {
            let m = rows[i], d = day(m), prev = i > 0 ? rows[i - 1] : nil
            var first = prev == nil || prev?.senderId != m.senderId || at(m).timeIntervalSince(at(prev ?? m)) > 300
            if d != today { out.append(.day(d)); today = d; first = true }
            if m.id == model.unreadFrom { out.append(.unread); first = true }
            var album: [ChatMsg] = []
            if m.plain {
                album = [m]
                while i + 1 < rows.count, rows[i + 1].plain, rows[i + 1].senderId == m.senderId, rows[i + 1].id != model.unreadFrom,
                      day(rows[i + 1]) == d, let end = album.last, at(rows[i + 1]).timeIntervalSince(at(end)) <= 180 {
                    album.append(rows[i + 1])
                    i += 1
                }
                if album.count < 2 { album = [] }
            }
            let shown = album.last ?? m
            let next = i + 1 < rows.count ? rows[i + 1] : nil
            let last = next.map { $0.senderId != m.senderId || at($0).timeIntervalSince(at(shown)) > 300 || day($0) != d || $0.id == model.unreadFrom } ?? true
            let mine = m.senderId == model.me, who = model.people[m.senderId], orig = byId[m.replyTo]
            let status = m.pending ? "wait" : model.isRoom || !mine ? "" : (model.read ?? .distantPast) >= at(m) ? "read"
                : (model.delivered ?? .distantPast) >= at(m) ? "delivered" : "sent"
            let gone = orig?.deleted ?? m.replyDeleted
            let said = orig?.content ?? m.replyContent
            out.append(.bubble(BubbleData(
                m: m, album: album, mine: mine, room: model.isRoom,
                name: who?.name ?? (m.senderName.isEmpty ? "عضو" : m.senderName), face: who?.avatar ?? m.senderAvatar,
                first: first, last: last, status: status,
                quoteName: m.replyTo.isEmpty ? "" : model.name(orig?.senderId ?? m.replySender),
                quoteText: gone ? "حُذفت هذه الرسالة" : said.isEmpty ? "رسالة" : said
            )))
            i += 1
        }
        return out
    }

    private var list: some View {
        GeometryReader { g in
            let most = (min(g.size.width, 760) - 20) * 0.8
            ScrollViewReader { proxy in
                ScrollView {
                    LazyVStack(spacing: 0) {
                        if model.hasMore {
                            Group { if model.older { Spinner(size: 24, color: p.b500) } else { Color.clear } }
                                .frame(height: 40)
                                .onAppear { if landed { Task { await older(proxy) } } }
                        } else { rule }
                        ForEach(lines) { line in
                            switch line {
                            case .day(let d): dayLine(d)
                            case .unread: unreadLine
                            case .bubble(let b): bubble(b, most)
                            }
                        }
                        ForEach(Array(model.uploads.enumerated()), id: \.offset) { _, u in uploadRow(u) }
                        if model.messages.isEmpty {
                            Text("لا توجد رسائل بعد — ابدأ بالسلام.").font(.app(size: 14)).foregroundColor(p.b600).padding(.vertical, 40)
                        }
                        Color.clear.frame(height: 12).id("end")
                            .onAppear { atEnd = true; fresh = 0 }
                            .onDisappear { atEnd = false }
                    }
                    .padding(.horizontal, 10).padding(.top, 8)
                    .frame(maxWidth: 760)
                    .frame(maxWidth: .infinity, minHeight: g.size.height, alignment: .bottom)
                }
                .scrollDismissesKeyboard(.interactively)
                .overlay(alignment: .bottomTrailing) { if landed && !atEnd { downButton(proxy) } }
                .onAppear { land(proxy) }
                .onChange(of: model.messages.last?.id) { _ in arrived(proxy) }
                .onChange(of: model.uploads.count) { _ in withAnimation { proxy.scrollTo("end", anchor: .bottom) } }
                .onChange(of: typing) { on in
                    if on && atEnd { DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { withAnimation { proxy.scrollTo("end", anchor: .bottom) } } }
                }
                .onChange(of: target) { id in if !id.isEmpty { Task { await jump(id, proxy) } } }
            }
        }
    }

    private func land(_ proxy: ScrollViewProxy) {
        guard !landed else { return }
        let go = { if model.unreadFrom.isEmpty { proxy.scrollTo("end", anchor: .bottom) } else { proxy.scrollTo("unread", anchor: .top) } }
        go()
        /* القائمةُ كسولةٌ: يُعاد بعد أن تُقاس فلا تقف في غير موضعها */
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) { go() }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) { landed = true }
    }

    private func arrived(_ proxy: ScrollViewProxy) {
        guard landed, let m = model.messages.last else { return }
        if atEnd || m.senderId == model.me {
            withAnimation(.easeOut(duration: 0.2)) { proxy.scrollTo("end", anchor: .bottom) }
        } else { fresh += 1 }
    }

    private func older(_ proxy: ScrollViewProxy) async {
        let top = model.messages.first?.id ?? ""
        if await model.loadOlder() { proxy.scrollTo(top, anchor: .top) }
    }

    /// يذهب إلى رسالةٍ بعينها — ويُنزل ما قبلها حتّى يجدها.
    private func jump(_ id: String, _ proxy: ScrollViewProxy) async {
        target = ""
        var left = 8
        while !model.messages.contains(where: { $0.id == id }) {
            guard left > 0, await model.loadOlder() else { return say("الرسالة أقدم ممّا في المحادثة") }
            left -= 1
        }
        /* صورةٌ في مجموعةٍ تُعرف بأوّلها */
        var row = id
        for case .bubble(let b) in lines where b.album.contains(where: { $0.id == id }) { row = b.m.id }
        withAnimation { proxy.scrollTo(row, anchor: .center) }
        flash = row
        try? await Task.sleep(nanoseconds: 1_800_000_000)
        if flash == row { flash = "" }
    }

    private func bubble(_ b: BubbleData, _ most: CGFloat) -> some View {
        Bubble(d: b, me: model.me, max: most - (b.room && !b.mine ? 38 : 0), flash: flash == b.m.id, names: model.names, myName: model.myName,
               act: BubbleActs(
                menu: { m in typing = false; pop = .menu(m) },
                reply: { m in reply(m) },
                jump: { target = $0 },
                image: { u in if let u = absURL(u) { pop = .image(u) } },
                react: { m, e in Task { if let why = await model.react(m, e) { say(why) } } },
                profile: { shell.go("/members/\($0)") },
                file: { m, save in openFile(m, save) }
               ))
            .padding(.top, b.first ? 8 : 2)
    }

    private var rule: some View {
        Text(model.isRoom
             ? "الغرف للذكر والعلم والشعر، وتُفحص الرسائلُ قبل نشرها. اضغط مطوّلاً على رسالةٍ لأدواتها أو للإبلاغ عنها."
             : "تُفحص الرسائلُ حفظاً لأدب الملتقى. اضغط مطوّلاً على رسالةٍ لأدواتها، واسحبها للردّ عليها.")
            .font(.app(size: 11.5)).foregroundColor(p.b600).lineSpacing(4).multilineTextAlignment(.center)
            .padding(.horizontal, 12).padding(.vertical, 6).frame(maxWidth: .infinity)
            .background(RoundedRectangle(cornerRadius: 12).fill(p.surface.opacity(0.7)))
            .padding(.bottom, 8)
    }

    private func dayLine(_ d: String) -> some View {
        Text(d.isEmpty ? "" : Clock.pretty(d)).font(.app(size: 11.5, weight: .bold)).foregroundColor(p.b600)
            .padding(.horizontal, 12).padding(.vertical, 4).background(Capsule().fill(p.surface.opacity(0.9))).padding(.vertical, 12)
    }

    private var unreadLine: some View {
        HStack(spacing: 8) {
            Hr(color: emerald.opacity(0.3))
            Text("رسائل غير مقروءة").font(.app(size: 12, weight: .bold)).foregroundColor(p.live).fixedSize()
            Hr(color: emerald.opacity(0.3))
        }
        .padding(.vertical, 12)
    }

    private func uploadRow(_ label: String) -> some View {
        HStack {
            VStack(alignment: .leading, spacing: 0) {
                Text(label).font(.app(size: 13, weight: .bold)).foregroundColor(p.b800).lineLimit(1)
                Text("جارٍ الإرسال…").font(.app(size: 11)).foregroundColor(p.b700)
            }
            .lead()
            Spinner(size: 18, color: p.b700)
        }
        .padding(.horizontal, 12).padding(.vertical, 8).frame(width: 224)
        .background(RoundedRectangle(cornerRadius: 16).fill(p.b100))
        .frame(maxWidth: .infinity, alignment: .trailing)
        .padding(.top, 8)
    }

    private func downButton(_ proxy: ScrollViewProxy) -> some View {
        Button { withAnimation { proxy.scrollTo("end", anchor: .bottom) } } label: {
            Glyph(Ic.down, 20, p.b700).frame(width: 44, height: 44)
                .background(Circle().fill(p.surface).shadow(color: .black.opacity(0.12), radius: 4, y: 2)).overlay(Circle().stroke(p.sand200))
        }
        .buttonStyle(Pressable())
        .overlay(alignment: .top) { if fresh > 0 { CountDot(n: fresh).offset(y: -8) } }
        .padding(8)
        .accessibilityLabel(fresh > 0 ? "إلى آخر الرسائل — \(arNum(fresh)) جديدة" : "إلى آخر الرسائل")
    }

    // MARK: الأسفل

    @ViewBuilder
    private var foot: some View {
        if blocked {
            HStack(spacing: 12) {
                Text(model.blockedByMe ? "حظرتَ هذا العضو، فلا تراسله ولا يراسلك." : "لا يمكنك مراسلة هذا العضو.")
                    .font(.app(size: 13)).foregroundColor(p.b700)
                if model.blockedByMe {
                    SolidButton(label: "إلغاء الحظر", main: false, size: 13, height: 38) { Task { say(await model.unblock()) } }
                }
            }
            .frame(maxWidth: .infinity).padding(.horizontal, 16).padding(.vertical, 12)
            .background(p.surface.ignoresSafeArea(edges: .bottom))
            .overlay(alignment: .top) { Hr(color: p.sand200.opacity(0.7)) }
        } else {
            ChatComposer(
                text: $text, reply: $replyTo, editing: $editing, typing: $typing,
                replyName: replyTo.map { model.name($0.senderId) } ?? "",
                people: model.isRoom ? model.people.values.filter { $0.id != model.me }.sorted { Arabic.less($0.name, $1.name) } : [],
                canVoice: canVoice, canAttach: isAdmin,
                submit: submit,
                voice: { f, ms in
                    let r = take()
                    Task {
                        guard let d = try? Data(contentsOf: f) else { return fail("تعذّر إرسال التسجيل") }
                        if let e = await model.upload("رسالة صوتية", d, mime: "audio/mp4", ["ms": String(ms)], replyTo: r) { fail(e) }
                        try? FileManager.default.removeItem(at: f)
                    }
                },
                image: { photoOn = true },
                file: { fileOn = true },
                ping: { model.ping($0) },
                failed: fail
            )
        }
    }

    /// يأخذ ما يُردُّ عليه ويرفعه من الصندوق.
    private func take() -> String? {
        let r = replyTo?.id
        replyTo = nil
        return r
    }

    private func submit() {
        let body = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !body.isEmpty else { return }
        model.ping("idle")
        text = ""
        fault = ""
        if let e = editing {
            editing = nil
            if body == e.content { return }
            Task {
                if let why = await model.edit(e, body) {
                    fail(why)
                    editing = e
                    text = body
                }
            }
            return
        }
        let r = take()
        Task {
            if let why = await model.send(body, replyTo: r) {
                fail(why)
                if text.isEmpty { text = body }
            }
        }
    }

    private func sendImage(_ x: PhotosPickerItem) {
        let caption = text.trimmingCharacters(in: .whitespacesAndNewlines), r = take()
        Task {
            guard let d = try? await x.loadTransferable(type: Data.self), let img = UIImage(data: d), let jpg = Pic.shrink(img, side: 1600) else {
                return fail("تعذّرت قراءةُ الصورة")
            }
            if let e = await model.upload("صورة", jpg, mime: "image/jpeg", ["caption": caption], replyTo: r) { return fail(e) }
            if text.trimmingCharacters(in: .whitespacesAndNewlines) == caption { text = "" }
        }
    }

    private func sendFile(_ u: URL) {
        let open = u.startAccessingSecurityScopedResource()
        defer { if open { u.stopAccessingSecurityScopedResource() } }
        guard let d = try? Data(contentsOf: u) else { return fail("تعذّرت قراءةُ الملفّ") }
        if d.count > 9 * 1024 * 1024 { return fail("الملفّ كبير — الحدّ تسعة ميغابايت") }
        let name = u.lastPathComponent, r = take()
        Task { if let e = await model.upload(name, d, mime: "application/pdf", ["name": name], replyTo: r) { fail(e) } }
    }

    private func openFile(_ m: ChatMsg, _ save: Bool) {
        say("جارٍ تنزيل الملف…")
        Task {
            guard let got = await VoiceDeck.file(m.fileUrl) else { return say("تعذّر تنزيل الملف") }
            let raw = (m.fileName.isEmpty ? "ملف" : m.fileName).replacingOccurrences(of: "/", with: "-")
            let out = FileManager.default.temporaryDirectory.appendingPathComponent(raw.lowercased().hasSuffix(".pdf") ? raw : raw + ".pdf")
            try? FileManager.default.removeItem(at: out)
            guard (try? FileManager.default.copyItem(at: got, to: out)) != nil else { return say("تعذّر تنزيل الملف") }
            note = ""
            if save { shareItems([out]) } else { preview = out }
        }
    }

    private func reply(_ m: ChatMsg) {
        guard !blocked else { return }
        if editing != nil { editing = nil; text = "" }
        replyTo = m
        typing = true
    }

    private func say(_ s: String) {
        note = s
        DispatchQueue.main.asyncAfter(deadline: .now() + 3) { if note == s { note = "" } }
    }

    private func fail(_ s: String) {
        fault = s
        DispatchQueue.main.asyncAfter(deadline: .now() + 6) { if fault == s { fault = "" } }
    }

    private func pin(_ m: ChatMsg?) {
        Task { say(await model.pin(m) ?? (m != nil ? "ثُبّتت الرسالة في أعلى الغرفة" : "أُلغي التثبيت")) }
    }

    private func report(_ m: ChatMsg) {
        let why = reason
        reason = ""
        Task {
            say(await model.report(m, reason: why))
            if model.people[m.senderId]?.isAdmin != true && !model.blockedByMe { ask = .block(m.senderId) }
        }
    }

    private var question: String {
        switch ask {
        case .block(let who): return "حظر \(model.name(who))؟ لا ترى رسائله في الغرف، ولا يراسلك ولا تراسله. وتُلغيه متى شئت من «حسابي»."
        case .delete: return "حذف هذه الرسالة؟ لا يمكن التراجع."
        case .erase: return "مسح كل رسائل هذه المحادثة نهائياً؟ لا يمكن التراجع."
        case nil: return ""
        }
    }

    private var yes: String {
        switch ask {
        case .block: return "حظر"
        case .erase: return "مسح"
        default: return "حذف"
        }
    }

    private func answer(_ a: Ask) {
        Task {
            switch a {
            case .block(let who): say(await model.block(who))
            case .delete(let m): if let e = await model.delete(m) { fail(e) }
            case .erase: if let e = await model.erase() { fail(e) }
            }
        }
    }

    // MARK: النوافذ

    @ViewBuilder
    private func window(_ x: Pop) -> some View {
        switch x {
        case .menu(let m): menu(m)
        case .forward(let m): ForwardSheet(m: m, here: model.id) { say("حُوّلت إلى «\($0)»") }
        case .saved:
            SavedSheet(conversation: model.id, me: model.me, drop: { await model.keep($0, false) }) { id in
                after = { target = id }
                pop = nil
            }
        case .members: RoomMembersSheet(roomId: model.id, title: model.title)
        case .image(let u): ImageViewer(url: u)
        }
    }

    private struct Item: Identifiable {
        let id: String
        let mark: Mark
        var danger = false
        let run: () -> Void
    }

    /// أدواتُ الرسالة: التفاعلاتُ في صفٍّ، ثمّ ما يصحّ منها لهذه الرسالة.
    private func items(_ m: ChatMsg) -> [Item] {
        let mine = m.senderId == model.me
        let recent = Clock.now().timeIntervalSince(m.date ?? .distantPast) < editWindow
        let plain = m.content.isEmpty || m.content == imageText
        var out: [Item] = []
        if !blocked { out.append(Item(id: "ردّ", mark: Ci.reply) { reply(m) }) }
        if m.kind == "text" || (m.isImage && !plain) {
            out.append(Item(id: "نسخ النصّ", mark: Ci.copy) { UIPasteboard.general.string = m.content; say("نُسخت الرسالة") })
        }
        if m.isVoice ? canVoice : m.isImage || m.isFile ? isAdmin : true { out.append(Item(id: "تحويل", mark: Ci.forward) { pop = .forward(m) }) }
        if m.isImage { out.append(Item(id: "تنزيل", mark: Ci.download) { if let u = absURL(m.imageUrl) { savePicture(u) } }) }
        if m.isFile { out.append(Item(id: "تنزيل", mark: Ci.download) { openFile(m, true) }) }
        if m.isVoice {
            out.append(Item(id: "تنزيل", mark: Ci.download) {
                Task { if let f = await VoiceDeck.file(m.audioUrl) { shareItems([f]) } else { say("تعذّر تنزيل التسجيل") } }
            })
        }
        if model.canPin {
            let on = model.pinned?.id == m.id
            out.append(Item(id: on ? "إلغاء التثبيت" : "تثبيت في أعلى الغرفة", mark: Ci.pin) { pin(on ? nil : m) })
        }
        let kept = model.saved.contains(m.id)
        out.append(Item(id: kept ? "رفعها من المحفوظة" : "حفظ الرسالة", mark: kept ? Ci.marked : Ci.mark) { Task { say(await model.keep(m.id, !kept)) } })
        if mine && recent && (m.kind == "text" || m.isImage) {
            out.append(Item(id: "تعديل", mark: Ic.pencil) {
                replyTo = nil
                editing = m
                text = plain ? "" : m.content
                typing = true
            })
        }
        if !mine { out.append(Item(id: "إبلاغ", mark: Ci.flag, danger: true) { reportFor = m }) }
        if !mine && model.isRoom && model.people[m.senderId]?.isAdmin != true {
            out.append(Item(id: "حظر الكاتب", mark: Ci.ban, danger: true) { ask = .block(m.senderId) })
        }
        if (mine && recent) || isAdmin { out.append(Item(id: "حذف", mark: Ci.trash, danger: true) { ask = .delete(m) }) }
        return out
    }

    private func menu(_ m: ChatMsg) -> some View {
        let list = items(m)
        let now = m.reactions.first { $0.u == model.me }?.e ?? ""
        return ScrollView {
            VStack(spacing: 0) {
                HStack(spacing: 0) {
                    ForEach(Self.reactions, id: \.self) { e in
                        Button {
                            after = { Task { if let why = await model.react(m, e == now ? "" : e) { say(why) } } }
                            pop = nil
                        } label: {
                            Text(e).font(.system(size: 26)).frame(maxWidth: .infinity, minHeight: 48)
                                .background(Circle().fill(e == now ? p.b100 : .clear)).contentShape(Rectangle())
                        }
                        .buttonStyle(Pressable())
                        .accessibilityLabel("تفاعل \(e)")
                        .accessibilityAddTraits(e == now ? .isSelected : [])
                    }
                }
                .padding(8)
                Hr(color: p.sand200.opacity(0.7))
                ForEach(list) { x in
                    Button {
                        after = x.run
                        pop = nil
                    } label: {
                        HStack(spacing: 12) {
                            Glyph(x.mark, 18, x.danger ? p.red : p.b800).opacity(0.8)
                            Text(x.id).font(.app(size: 15)).foregroundColor(x.danger ? p.red : p.b800).lead()
                        }
                        .padding(.horizontal, 20).frame(minHeight: 46).contentShape(Rectangle())
                    }
                    .buttonStyle(Pressable())
                }
            }
            .padding(.top, 18).padding(.bottom, 8)
        }
        .background(p.surface.ignoresSafeArea())
        .environment(\.layoutDirection, .rightToLeft)
        .presentationDetents([.height(CGFloat(90 + list.count * 46 + 20))])
        .presentationDragIndicator(.visible)
    }
}

// MARK: - سطرُ رسالةٍ في البحث والمحفوظة

struct HitRow: View {
    @Environment(\.palette) private var p
    let h: ChatView.Hit
    let size: CGFloat
    let lines: Int
    let tap: () -> Void

    var body: some View {
        Button(action: tap) {
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 8) {
                    Text(h.name).font(.app(size: 12, weight: .bold)).foregroundColor(p.b700).lineLimit(1).lead()
                    Text(h.day).font(.app(size: 12)).foregroundColor(p.b500)
                }
                Text(h.content).font(.app(size: size)).foregroundColor(lines > 2 ? p.b800 : p.b700).lineSpacing(3).lineLimit(lines).multilineTextAlignment(.leading)
            }
            .padding(.horizontal, 12).padding(.vertical, 8).lead().contentShape(Rectangle())
        }
        .buttonStyle(Pressable())
    }
}

private struct ForwardSheet: View {
    @EnvironmentObject private var repo: Repo
    @Environment(\.palette) private var p
    @Environment(\.dismiss) private var dismiss
    let m: ChatMsg
    let here: String
    let done: (String) -> Void
    @State private var term = ""
    @State private var busy = ""

    var body: some View {
        SheetBox(title: "تحويل الرسالة إلى…") {
            Text(m.content).font(.app(size: 13)).foregroundColor(p.b700).lineLimit(2).padding(.horizontal, 12).padding(.vertical, 6).lead()
                .background(RoundedRectangle(cornerRadius: 12).fill(p.b50)).padding(.bottom, 8)
            SearchBox(hint: "ابحث عن محادثة...", text: $term).padding(.bottom, 8)
            let list = (repo.conversations ?? []).filter { Arabic.contains($0.name, term) }
            LazyVStack(spacing: 0) {
                ForEach(Array(list.enumerated()), id: \.element.id) { i, c in
                    if i > 0 { Hr() }
                    PickRow(name: c.name, face: { ConvFace(c: c, size: 36) }, tail: {
                        if busy == c.id { Spinner(size: 18, color: p.b500) } else if c.id == here {
                            Text("هذه المحادثة").font(.app(size: 11)).foregroundColor(p.b500)
                        }
                    }) { go(c) }
                }
                if list.isEmpty { Text("لا محادثة بهذا الاسم.").font(.app(size: 14)).foregroundColor(p.b600).padding(16) }
            }
            .flat(radius: 12)
        }
    }

    private func go(_ c: Conversation) {
        guard busy.isEmpty else { return }
        busy = c.id
        Task {
            defer { busy = "" }
            do {
                _ = try await Net.send("POST", "/api/chat/\(c.id)", ["forward": m.id])
                dismiss()
                done(c.name)
            } catch { Toast.show(Net.message(error)) }
        }
    }
}

private struct SavedSheet: View {
    @Environment(\.palette) private var p
    let conversation: String
    let me: String
    let drop: (String) async -> String
    let open: (String) -> Void
    @State private var list: [ChatView.Hit]?
    @State private var failed = ""

    var body: some View {
        SheetBox(title: "الرسائل المحفوظة") {
            if let list, !list.isEmpty {
                ForEach(Array(list.enumerated()), id: \.element.id) { i, h in
                    if i > 0 { Hr() }
                    HStack(alignment: .top, spacing: 0) {
                        HitRow(h: h, size: 14, lines: 3) { open(h.id) }
                        GlyphButton(Ci.marked, "رفعها من المحفوظة", size: 20, box: 40, color: p.gold600) {
                            Task {
                                Toast.show(await drop(h.id))
                                self.list?.removeAll { $0.id == h.id }
                            }
                        }
                        .padding(.top, 6)
                    }
                }
            } else if list != nil || !failed.isEmpty {
                Text(failed.isEmpty ? "لا رسائل محفوظة في هذه المحادثة. اضغط مطوّلاً على رسالةٍ واختر «حفظ الرسالة»." : failed)
                    .font(.app(size: 14)).foregroundColor(p.b600).lineSpacing(5).multilineTextAlignment(.center)
                    .frame(maxWidth: .infinity).padding(.vertical, 24)
            } else {
                Spinner(size: 26, color: p.b500).frame(maxWidth: .infinity).padding(.vertical, 24)
            }
        }
        .task {
            do { list = try await Net.get("/api/chat/saved?conversation=\(conversation)").arr("saved").map { ChatView.Hit.parse($0, me: me) } }
            catch { failed = Net.message(error) }
        }
    }
}
