import Foundation
import Security

/// الرفُّ المشترك بين التطبيق وأدوات الشاشة الرئيسيّة (مجموعةُ آبل `group.com.shathuly.app`):
/// يضع التطبيقُ ما تعرضه الأدوات، وتضع الأدواتُ ما عُلّم فيها حتّى يأخذه التطبيق.
enum Shelf {
    static let group = "group.com.shathuly.app"
    static let defaults = UserDefaults(suiteName: group) ?? .standard

    static let tasbihKey = "tasbih_v1"
    static let dayKey = "tasbih_wird_v1"
    private static let dataKey = "widget_data"
    private static let marksKey = "widget_marks"
    private static let armKey = "tasbih_widget_arm"
    static let themeKey = "widget_theme"

    static var data: WidgetData? {
        get { decode(dataKey) }
        set { encode(newValue, dataKey) }
    }

    /// ما عُلّم في الأداة ولم يأخذه التطبيقُ بعد.
    static var marks: [LogRow] {
        get { decode(marksKey) ?? [] }
        set { encode(newValue.isEmpty ? nil : newValue, marksKey) }
    }

    static var day: TasbihDay? {
        get { decode(dayKey) }
        set { encode(newValue, dayKey) }
    }

    /// المسبحةُ الحرّة: العدُّ والحدّ.
    static var free: (count: Int, target: Int) {
        let p = (defaults.string(forKey: tasbihKey) ?? "").split(separator: "|").map { Int($0) ?? 0 }
        return (max(0, p.first ?? 0), p.count > 1 ? max(0, p[1]) : 33)
    }

    static func setFree(_ count: Int) {
        let p = (defaults.string(forKey: tasbihKey) ?? "").split(separator: "|").map(String.init)
        defaults.set("\(count)|\(p.count > 1 ? p[1] : "33")|\(p.count > 2 ? p[2] : "0")", forKey: tasbihKey)
    }

    /// «↺» وقد ضُغط مرّةً — ينتظر الثانيةَ أربعَ ثوانٍ.
    static let armFor: TimeInterval = 4
    static var armedAt: Date? {
        get {
            let at = defaults.double(forKey: armKey)
            guard at > 0 else { return nil }
            let d = Date(timeIntervalSince1970: at)
            return (0..<armFor).contains(Date().timeIntervalSince(d)) ? d : nil
        }
        set { defaults.set(newValue?.timeIntervalSince1970 ?? 0, forKey: armKey) }
    }

    /// عند الخروج من الحساب — لا يبقى شيءٌ لصاحبه.
    static func wipe() {
        for k in [dataKey, marksKey, dayKey, armKey] { defaults.removeObject(forKey: k) }
        Vault.put(nil)
    }

    private static func decode<T: Decodable>(_ k: String) -> T? {
        defaults.data(forKey: k).flatMap { try? JSONDecoder().decode(T.self, from: $0) }
    }

    private static func encode<T: Encodable>(_ v: T?, _ k: String) {
        if let v, let d = try? JSONEncoder().encode(v) { defaults.set(d, forKey: k) } else { defaults.removeObject(forKey: k) }
    }
}

/// جلسةُ العضو للأدوات — في سلسلة مفاتيح الجهاز لا في ملفّ، ولا تُنقل إلى جهازٍ آخر.
/// بها تُرسل الأداةُ ما عُلّم فيها دون فتح التطبيق.
enum Vault {
    private static var last: String?

    private static var query: [String: Any] {
        [kSecClass as String: kSecClassGenericPassword,
         kSecAttrService as String: "com.shathuly.widgets",
         kSecAttrAccount as String: "session",
         kSecAttrAccessGroup as String: Shelf.group]
    }

    static func put(_ v: String?) {
        if let v, v == last { return }
        last = v
        SecItemDelete(query as CFDictionary)
        guard let v else { return }
        var q = query
        q[kSecValueData as String] = Data(v.utf8)
        q[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
        SecItemAdd(q as CFDictionary, nil)
    }

    static func get() -> String? {
        var q = query
        q[kSecReturnData as String] = true
        var out: CFTypeRef?
        guard SecItemCopyMatching(q as CFDictionary, &out) == errSecSuccess, let d = out as? Data else { return nil }
        return String(data: d, encoding: .utf8)
    }
}

// MARK: - ما تعرضه الأدوات

struct WidgetData: Codable {
    struct Day: Codable {
        let date: String
        /// الفجرُ والشروقُ والظهرُ والعصرُ والمغربُ والعشاء.
        let times: [Date?]
        let estimated: Bool

        static let names = ["الفجر", "الشروق", "الظهر", "العصر", "المغرب", "العشاء"]
        static let keys = ["fajr", "sunrise", "dhuhr", "asr", "maghrib", "isha"]
    }

    struct Wird: Codable {
        let id: String
        let title: String
        let sub: String
        let target: Int
        /// الأيّامُ التي هو مقرّرٌ فيها ممّا حُسب.
        let on: Set<String>
    }

    struct Item: Codable {
        let id: String
        let title: String
        let target: Int
        let at: String
        let awradId: String?
    }

    var at: Date
    var tz: String
    var skew: Double
    var place: String
    var weather: String
    var prayers: [Day]
    var awrad: [Wird]
    var items: [Item]
    /// ما أُنجز في كلّ يوم.
    var done: [String: Set<String>]

    // MARK: ما يُحسب منها

    /// اللحظةُ بساعة الخادم.
    func server(_ device: Date) -> Date { device.addingTimeInterval(skew) }
    func device(_ server: Date) -> Date { server.addingTimeInterval(-skew) }

    func today(_ device: Date) -> String {
        let f = DateFormatter()
        f.calendar = Calendar(identifier: .gregorian)
        f.locale = Locale(identifier: "en_US_POSIX")
        f.timeZone = Clock.zone(tz)
        f.dateFormat = "yyyy-MM-dd"
        return f.string(from: server(device))
    }

    /// منتصفُ الليل القادم بمنطقة العضو (بساعة الجهاز).
    func midnight(after device: Date) -> Date {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = Clock.zone(tz)
        let start = c.startOfDay(for: server(device))
        return self.device(c.date(byAdding: .day, value: 1, to: start) ?? start.addingTimeInterval(86_400))
    }

    func wirds(_ date: String) -> [Wird] { awrad.filter { $0.on.contains(date) } }

    /// أُنجز الوردُ في ذلك اليوم؟ — وما عُلّم في الأداة أحدثُ ممّا وضعه التطبيق.
    func isDone(_ id: String, _ date: String) -> Bool {
        let mine = Shelf.marks.filter { $0.awradId == id && $0.date == date }.max { $0.updatedAt < $1.updatedAt }
        return mine?.done ?? (done[date]?.contains(id) == true)
    }

    /// أذكارُ «أورادي» اليوم — وما رُبط بوردٍ لا يظهر قبل يومه.
    func items(_ date: String) -> [Item] {
        items.filter { i in
            guard let id = i.awradId, let w = awrad.first(where: { $0.id == id }) else { return true }
            return w.on.contains(date)
        }
    }

    func isDone(_ i: Item, _ st: TasbihDay) -> Bool {
        st.done.contains(i.id) || (i.awradId.map { isDone($0, st.date) } ?? false)
    }

    func due(_ i: Item, _ device: Date) -> Bool {
        if i.at.isEmpty { return true }
        let now = server(device)
        if let k = Day.keys.firstIndex(of: i.at) {
            guard let t = prayers.first(where: { $0.date == today(device) })?.times[k] else { return true }
            return now >= t
        }
        let p = i.at.split(separator: ":").compactMap { Int($0) }
        guard p.count == 2 else { return true }
        var c = Calendar(identifier: .gregorian)
        c.timeZone = Clock.zone(tz)
        let n = c.dateComponents([.hour, .minute], from: now)
        return (n.hour ?? 0) * 60 + (n.minute ?? 0) >= p[0] * 60 + p[1]
    }

    /// حالُ «أورادي» اليوم — ويومٌ جديدٌ يبدأ من الصفر.
    func state(_ device: Date) -> TasbihDay {
        let t = today(device)
        guard let st = Shelf.day else { return .empty(t) }
        return st.date == t ? st : .empty(t, mode: st.mode)
    }

    func next(_ st: TasbihDay, _ device: Date) -> Item? {
        items(st.date).first { !isDone($0, st) && due($0, device) }
    }
}

// MARK: - ما تفعله الأدوات

enum WidgetActions {
    private static let lock = NSLock()

    private static func stamp(_ d: WidgetData) -> String {
        let f = ISO8601DateFormatter()
        f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return f.string(from: d.server(Date()))
    }

    private static func mark(_ d: WidgetData, _ id: String, _ date: String, _ done: Bool) {
        guard let w = d.awrad.first(where: { $0.id == id }) else { return }
        var rows = Shelf.marks.filter { !($0.awradId == id && $0.date == date) }
        rows.append(LogRow(awradId: id, date: date, done: done, count: done ? w.target : 0, updatedAt: stamp(d), dirty: true))
        Shelf.marks = rows
    }

    static func toggle(_ id: String, _ date: String) {
        lock.lock()
        defer { lock.unlock() }
        guard let d = Shelf.data, date <= d.today(Date()) else { return }
        mark(d, id, date, !d.isDone(id, date))
    }

    /// عدّةٌ واحدة — وتُرجع أفي «أورادي» هي (فتُرسل).
    static func tap() -> Bool {
        lock.lock()
        defer { lock.unlock() }
        Shelf.armedAt = nil
        guard let d = Shelf.data, Shelf.day?.wird == true else {
            Shelf.setFree(Shelf.free.count + 1)
            return false
        }
        let now = Date()
        var st = d.state(now)
        let list = d.items(st.date)
        guard let item = list.first(where: { $0.id == st.cur }), !d.isDone(item, st) else {
            /* تمّ الذكرُ — فينتقل إلى التالي ولا يُعدّ عليه */
            st.cur = d.next(st, now)?.id
            Shelf.day = st
            return true
        }
        let n = st.count(item.id) + 1
        st.counts[item.id] = n
        if n >= item.target {
            st.done.insert(item.id)
            /* يُعلَّم الوردُ المربوطُ إذا تمّت أذكارُه كلُّها */
            if let id = item.awradId, !d.isDone(id, st.date), !list.contains(where: { $0.awradId == id && !st.done.contains($0.id) }) {
                mark(d, id, st.date, true)
            }
        }
        Shelf.day = st
        return true
    }

    /// بضغطتين: الأولى تُنبّه والثانيةُ تصفّر.
    static func reset() {
        lock.lock()
        defer { lock.unlock() }
        guard Shelf.armedAt != nil else { Shelf.armedAt = Date(); return }
        Shelf.armedAt = nil
        guard let d = Shelf.data, Shelf.day?.wird == true else { Shelf.setFree(0); return }
        var st = d.state(Date())
        guard let id = st.cur ?? d.next(st, Date())?.id else { return }
        st.counts[id] = nil
        st.done.remove(id)
        st.resets[id] = Int64(d.server(Date()).timeIntervalSince1970 * 1000)
        Shelf.day = st
    }
}

/// إرسالُ ما في الأداة إلى الموقع دون فتح التطبيق — وإن أخفق أرسله التطبيقُ عند فتحه.
enum WidgetPush {
    private static let lock = NSLock()
    private static var turn = 0

    /// بعد لحظةٍ من آخر لمسة — فلا يُنادى الخادمُ مع كلّ عدّة.
    static func later(_ wait: Double) {
        lock.lock()
        turn += 1
        let mine = turn
        lock.unlock()
        ProcessInfo.processInfo.performExpiringActivity(withReason: "shathuly.sync") { expired in
            if expired { return }
            let over = DispatchSemaphore(value: 0)
            Task.detached {
                try? await Task.sleep(nanoseconds: UInt64(wait * 1_000_000_000))
                if isLast(mine) { await send() }
                over.signal()
            }
            _ = over.wait(timeout: .now() + 20)
        }
    }

    private static func isLast(_ n: Int) -> Bool {
        lock.lock()
        defer { lock.unlock() }
        return n == turn
    }

    private static func send() async {
        guard let cookie = Vault.get() else { return }
        let rows = Shelf.marks.filter(\.dirty)
        if !rows.isEmpty {
            let changes: [JSON] = rows.map {
                ["awrad_id": $0.awradId, "log_date": $0.date, "done": $0.done, "count_done": $0.count, "changed_at": $0.updatedAt]
            }
            if await post("/api/app/v1/awrad-logs", ["changes": changes], cookie) != nil {
                /* يبقى السطرُ ليأخذه التطبيقُ — بلا علامة «لم يُرسل»، ما لم يُعلَّم ثانيةً */
                Shelf.marks = Shelf.marks.map { r in
                    var c = r
                    if rows.contains(r) { c.dirty = false }
                    return c
                }
            }
        }
        if let st = Shelf.day, st.wird, !st.date.isEmpty,
           let res = await post("/api/me/tasbih/progress", st.progress, cookie), var now = Shelf.day, now.merge(res.obj("progress")) {
            Shelf.day = now
        }
    }

    private static func post(_ path: String, _ body: JSON, _ cookie: String) async -> JSON? {
        guard let url = URL(string: "https://shathuly.com" + path), let data = try? JSONSerialization.data(withJSONObject: body) else { return nil }
        let c = URLSessionConfiguration.ephemeral
        c.timeoutIntervalForRequest = 12
        c.httpShouldSetCookies = false
        var r = URLRequest(url: url)
        r.httpMethod = "POST"
        r.httpBody = data
        r.setValue("application/json; charset=utf-8", forHTTPHeaderField: "Content-Type")
        r.setValue("application/json", forHTTPHeaderField: "Accept")
        r.setValue(cookie, forHTTPHeaderField: "Cookie")
        guard let (out, res) = try? await URLSession(configuration: c).data(for: r),
              (200...299).contains((res as? HTTPURLResponse)?.statusCode ?? 0)
        else { return nil }
        return (try? JSONSerialization.jsonObject(with: out)) as? JSON
    }
}
