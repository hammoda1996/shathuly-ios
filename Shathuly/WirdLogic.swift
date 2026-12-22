import Foundation

/// منطقُ صفحة الأوراد: ما التالي، وما فات وقتُه، ونوعُ كلّ وردٍ ونصوصُه — كـ`WirdLogic.kt`.
enum WirdLogic {
    private static let order = ["fajr", "dhuhr", "asr", "maghrib", "isha"]

    static func norm(_ s: String) -> String {
        var out = String.UnicodeScalarView()
        for u in s.unicodeScalars {
            switch u.value {
            case 0x64B...0x652, 0x670, 0x640: continue
            case 0x622, 0x623, 0x625: out.append("\u{627}")
            case 0x629: out.append("\u{647}")
            case 0x649: out.append("\u{64A}")
            default: out.append(u)
            }
        }
        return String(out)
    }

    private static func has(_ w: Wird, _ t: String) -> Bool { norm(w.title).contains(t) }

    /// «المفرد» بعد حزب البرّ أو البحر — كترتيب الموقع.
    private static func lined(_ list: [Wird]) -> [Wird] {
        let m = list.filter { has($0, "مفرد") }
        var rest = list.filter { !has($0, "مفرد") }
        guard let at = rest.lastIndex(where: { has($0, "حزب البر") }) else { return rest + m }
        rest.insert(contentsOf: m, at: at + 1)
        return rest
    }

    private static func time(_ p: PrayerDay?, _ k: String) -> Date? {
        switch k {
        case "fajr": return p?.fajr
        case "sunrise": return p?.sunrise
        case "dhuhr": return p?.dhuhr
        case "asr": return p?.asr
        case "maghrib": return p?.maghrib
        case "isha": return p?.isha
        default: return nil
        }
    }

    private static func past(_ d: Date?, _ now: Date) -> Bool { d.map { $0 <= now } ?? false }

    struct Next {
        let wird: Wird
        let due: Bool
        let at: Date?
    }

    static func next(_ list: [Wird], done: Set<String>, _ p: PrayerDay?, _ now: Date) -> Next? {
        let seq = lined(list.filter { !has($0, "قران") })
        if seq.isEmpty { return nil }
        let anchor = order.last { past(time(p, $0), now) } ?? "fajr"
        let from = seq.firstIndex { $0.prayer == anchor } ?? 0
        for w in seq[from...] where !done.contains(w.id) {
            let at = order.contains(w.prayer) ? time(p, w.prayer) : nil
            return Next(wird: w, due: past(at, now), at: at)
        }
        return nil
    }

    private static let slots = ["fajr", "morning", "dhuhr", "asr", "maghrib", "isha", "all"]

    static func groups(_ list: [Wird]) -> [String: Int] {
        var out: [String: Int] = [:]
        if !list.contains(where: { !$0.prayer.isEmpty }) {
            for w in list { out[w.id] = 6 }
            return out
        }
        var seg = "fajr"
        for w in list.contains(where: { has($0, "حزب البر") }) ? lined(list) : list {
            if order.contains(w.prayer) { seg = w.prayer }
            out[w.id] = slots.firstIndex(of: seg)
            if w.prayer == "fajr" { seg = "morning" }
        }
        return out
    }

    static func nowGroup(_ p: PrayerDay?, _ now: Date) -> Int {
        if p == nil { return -1 }
        for (g, k) in [(5, "isha"), (4, "maghrib"), (3, "asr"), (2, "dhuhr"), (1, "sunrise"), (0, "fajr")] where past(time(p, k), now) { return g }
        return 0
    }

    enum Kind { case prayer, quran, ahzab, adhkar, general, personal }

    static func kind(_ w: Wird) -> Kind {
        let t = norm(w.title)
        if !w.prayer.isEmpty { return .prayer }
        if norm(w.category).contains("قران") || t.contains("سوره") || t.contains("قران") { return .quran }
        if t.contains("حزب") || t.contains("الوظيفه") { return .ahzab }
        if t.contains("ذكر") || t.contains("اذكار") { return .adhkar }
        return .general
    }

    private static let forms: [String: [String]] = [
        "مرة": ["مرة واحدة", "مرتان", "مرات", "مرة"], "مرات": ["مرة واحدة", "مرتان", "مرات", "مرة"],
        "صفحة": ["صفحة واحدة", "صفحتان", "صفحات", "صفحة"], "صلاة": ["صلاة واحدة", "صلاتان", "صلوات", "صلاة"],
        "ركعة": ["ركعة واحدة", "ركعتان", "ركعات", "ركعة"], "حزب": ["حزب واحد", "حزبان", "أحزاب", "حزباً"],
    ]

    static func countText(_ n: Int, _ unit: String) -> String {
        let u = unit.trimmingCharacters(in: .whitespaces), num = arNum(n)
        if u.contains("حسب") { return n > 1 ? "\(num) — \(u)" : u }
        if u == "صلاة" && n <= 1 { return "" }
        guard let f = forms[u] else { return u.isEmpty ? (n > 0 ? num : "") : "\(num) \(u)" }
        switch n {
        case 1: return f[0]
        case 2: return f[1]
        case 3...10: return "\(num) \(f[2])"
        default: return "\(num) \(f[3])"
        }
    }

    /// السبتُ أوّلُ الأسبوع.
    static let week = [6, 0, 1, 2, 3, 4, 5]

    static func daysOf(_ w: Wird) -> [Int] { !w.days.isEmpty ? w.days : (0...6).contains(w.weekday) ? [w.weekday] : [] }

    static func short(_ d: Int) -> String {
        let n = Wird.days[max(0, min(6, d))]
        return n.hasPrefix("ال") ? String(n.dropFirst(2)) : n
    }

    static func daysText(_ d: [Int]) -> String {
        if d.isEmpty { return "" }
        if d.count == 1 { return "كلَّ \(Wird.days[d[0]])" }
        return week.filter { d.contains($0) }.map(short).joined(separator: "، ")
    }

    /// «17:30» ← «5:30 م».
    static func clock12(_ hm: String) -> String {
        let p = hm.split(separator: ":")
        guard p.count == 2, let h = Int(p[0]), Int(p[1]) != nil else { return "" }
        return "\(h % 12 == 0 ? 12 : h % 12):\(p[1]) \(h < 12 ? "ص" : "م")"
    }

    // MARK: زينةُ البطاقة بنوع الورد

    private static func dot(_ cx: Double, _ cy: Double, _ r: Double) -> String {
        func f(_ v: Double) -> String { String(format: "%.3f", locale: Locale(identifier: "en_US_POSIX"), v) }
        return "M \(f(cx - r)) \(f(cy)) a \(f(r)) \(f(r)) 0 1 0 \(f(2 * r)) 0 a \(f(r)) \(f(r)) 0 1 0 \(f(-2 * r)) 0 Z "
    }

    private static func ring(_ n: Int, _ cx: Double, _ cy: Double, _ r: Double, _ q: Double) -> String {
        (0..<n).map { i in
            let a = Double(i) * 2 * .pi / Double(n)
            return dot(cx + cos(a) * r, cy + sin(a) * r, q)
        }.joined()
    }

    static let decor: [Kind: Mark] = {
        let star = "M18 18h44v44h-44Z M40 8.9 L71.1 40 L40 71.1 L8.9 40 Z " + dot(40, 40, 11)
        let d: [Kind: String] = [
            .prayer: "M14 78V36M10 42h8M14 36l0-10M14 26l-3 6h6z M26 78V54h46v24M30 56q0-22 19-27q19 5 19 27M49 29v-8 M44 78v-10a5 5 0 0 1 10 0v10",
            .adhkar: ring(16, 40, 34, 24, 3.4) + dot(40, 64, 5) + "M37 69l-3 10h12l-3-10",
            .quran: "M40 30c-8-6-20-8-30-6v42c10-2 22 0 30 6c8-6 20-8 30-6V24c-10-2-22 0-30 6zM40 30v42 M18 36c6-1 12 0 16 2M18 46c6-1 12 0 16 2M46 38c4-2 10-3 16-2M46 48c4-2 10-3 16-2",
            .ahzab: star + dot(40, 40, 28),
            .personal: star,
            .general: ring(6, 40, 40, 13, 13) + dot(40, 40, 5),
        ]
        return d.mapValues { Mark($0, stroke: 2, box: 80) }
    }()
}
