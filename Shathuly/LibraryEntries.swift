import Foundation

// MARK: - المكتبةُ موادَّ لا ملفّات — كـ`LibraryLogic.kt` في أندرويد و`libraryEntries.ts` في الموقع

/// بطاقةٌ في المكتبة: مادّةٌ مفردة، أو مادّةٌ بصيغها («حزب البحر» نصّاً وتسجيلاً وملفّاً)،
/// أو سلسلةُ تسجيلاتٍ بعنوانٍ واحد. والجمعُ في العرض وحدَه: كلُّ صيغةٍ مادّتُها في الخادم.
struct LibEntry: Identifiable {
    enum Kind { case single, work, series }

    let key: String
    let type: Kind
    let title: String
    let author: String
    let category: String
    /// للمادّة: صيغُها بترتيب اقرأ/استمع/الملفّ/الرابط. وللسلسلة: حلقاتُها الأحدثُ أوّلاً.
    let items: [LibItem]
    let latest: Date

    var id: String { key }
    var lead: LibItem { items[0] }
    var favorite: Bool { items.contains(where: \.favorite) }
    var hits: Int { items.reduce(0) { $0 + $1.hits } }
}

/// رابطُ يوتيوب: مقطعٌ أو قائمةُ تشغيل.
struct YouTubeRef {
    let video: String
    let list: String

    var embed: String {
        let q = "autoplay=1&playsinline=1&rel=0&enablejsapi=1&hl=ar"
        let base = "https://www.youtube-nocookie.com/embed/"
        if video.isEmpty { return "\(base)videoseries?list=\(list)&\(q)" }
        return base + video + "?" + (list.isEmpty ? "" : "list=\(list)&") + q
    }

    private static func ok(_ s: String?) -> String {
        guard let s, (6...64).contains(s.count), s.allSatisfy({ $0.isASCII && ($0.isLetter || $0.isNumber || $0 == "_" || $0 == "-") }) else { return "" }
        return s
    }

    static func of(_ raw: String) -> YouTubeRef? {
        guard let c = URLComponents(string: raw.trimmingCharacters(in: .whitespacesAndNewlines)), var host = c.host?.lowercased() else { return nil }
        for h in ["www.", "m.", "music."] where host.hasPrefix(h) { host = String(host.dropFirst(h.count)); break }
        let path = c.path.components(separatedBy: "/")
        func q(_ k: String) -> String { ok(c.queryItems?.first { $0.name == k }?.value) }
        func at(_ i: Int) -> String? { path.indices.contains(i) ? path[i] : nil }
        var video = ""
        switch host {
        case "youtu.be": video = ok(at(1))
        case "youtube.com", "youtube-nocookie.com":
            video = ["shorts", "embed", "live", "v"].contains(at(1) ?? "") ? ok(at(2)) : q("v")
        default: return nil
        }
        let list = q("list")
        return video.isEmpty && list.isEmpty ? nil : YouTubeRef(video: video, list: list)
    }
}

/// مجموعةٌ يرتّبها العضوُ لنفسه، أو المشرفُ للجميع.
struct LibCollection: Identifiable {
    let id: String
    let name: String
    let isPublic: Bool
    let mine: Bool
    let owner: String
    let items: [String]

    static func list(_ o: JSON?) -> [LibCollection]? {
        guard let o, o["collections"] != nil else { return nil }
        return o.arr("collections").map { c in
            LibCollection(id: c.str("id"), name: c.str("name"), isPublic: c.bool("public"), mine: c.bool("mine"),
                          owner: c.str("owner_name"), items: c.strings("items"))
        }
    }
}

/// علامةٌ وُضعت في كتابٍ أو تسجيلٍ أو نصّ.
struct LibBookmark: Identifiable {
    let id: String
    let item: String
    let page: Int
    let seconds: Int
    let pct: Double
    let note: String

    var at: Double { page > 0 ? Double(page) : seconds > 0 ? Double(seconds) : pct }
    var place: String { Self.place(page: page, seconds: seconds, pct: pct) }

    static func place(page: Int = 0, seconds: Int = 0, pct: Double = 0) -> String {
        if page > 0 { return "صفحة \(arNum(page))" }
        if seconds > 0 { return "عند \u{2066}\(Audio.clock(Double(seconds)))\u{2069}" }
        if pct < 0.01 { return "أوّل المادّة" }
        return "\(arNum(Int((pct * 100).rounded())))٪ من النصّ"
    }

    static func one(_ m: JSON) -> LibBookmark {
        LibBookmark(id: m.str("id"), item: m.str("library_id"), page: m.int("page"), seconds: m.int("seconds"),
                    pct: (m["pct"] as? NSNumber)?.doubleValue ?? 0, note: m.str("note"))
    }

    static func list(_ o: JSON?) -> [LibBookmark] { (o?.arr("bookmarks") ?? []).map(one) }
}

typealias LibGroup = Lib

enum Lib {
    static let doneAt = 0.97
    private static let awrad = "الأوراد والأذكار"
    private static let inshad = "إنشاد"
    private static let order = ["text", "audio", "pdf", "link"]

    struct Cat: Identifiable {
        let id: String
        let title: String
        let note: String
        let icon: Mark
    }

    static let cats: [Cat] = [
        Cat(id: "awrad", title: "الأوراد والأذكار", note: "أورادُ الطريقة وأذكارُها: نصّاً وتسجيلاً وملفّاً", icon: Li.beads),
        Cat(id: "lessons", title: "الدروس والمجالس", note: "سلاسلُ المجالس بحلقاتها، والدروسُ العلميّة", icon: Li.circle),
        Cat(id: "books", title: "الكتب", note: "كتبٌ ورسائلُ تُقرأ في الملتقى نفسِه", icon: Li.book),
        Cat(id: "videos", title: "المرئيّات", note: "دروسٌ وقصائدُ وتلاواتٌ مرئيّة", icon: Li.video),
        Cat(id: "inshad", title: "الإنشاد", note: "القصائدُ والمجالسُ المُنشَدة", icon: Li.daff),
        Cat(id: "broadcasts", title: "البثّ المؤرشف", note: "تسجيلاتُ الدروس المباشرة بتاريخها", icon: Li.broadcast),
    ]

    // MARK: النوع

    static func isVideo(_ it: LibItem) -> Bool { it.kind == "link" && YouTubeRef.of(it.linkUrl) != nil }
    static func isPlaylist(_ it: LibItem) -> Bool { it.kind == "link" && YouTubeRef.of(it.linkUrl)?.video.isEmpty == true }

    static func action(_ it: LibItem) -> String {
        switch it.kind {
        case "text": return "اقرأ"
        case "audio": return "استمع"
        case "pdf": return "الملفّ"
        default: return isVideo(it) ? "شاهد" : "الرابط"
        }
    }

    static func label(_ it: LibItem) -> String {
        switch it.kind {
        case "text": return "نصّ"
        case "audio": return it.broadcast ? "بثٌّ مؤرشف" : "تسجيل"
        case "pdf": return "كتاب"
        default: return isPlaylist(it) ? "قائمة مرئيّات" : isVideo(it) ? "مرئيّ" : "رابط"
        }
    }

    static func noun(_ kind: String) -> String {
        ["text": "النصّ", "audio": "التسجيل", "pdf": "الملفّ"][kind] ?? "الرابط"
    }

    static func cat(_ it: LibItem) -> String { it.category.isEmpty ? "عام" : it.category }

    // MARK: الجمع

    private static func newest(_ a: LibItem, _ b: LibItem) -> Bool {
        (a.createdAt ?? .distantPast) > (b.createdAt ?? .distantPast)
    }

    /// البابُ الغالب — وعند التساوي بابُ أحدثها.
    private static func mainCategory(_ list: [LibItem]) -> String {
        var count: [String: Int] = [:]
        for i in list { count[cat(i), default: 0] += 1 }
        let most = count.values.max() ?? 0
        return cat(list.sorted(by: newest).first { count[cat($0)] == most } ?? list[0])
    }

    static func single(_ it: LibItem) -> LibEntry {
        LibEntry(key: "one:" + it.id, type: .single, title: it.title, author: it.author, category: cat(it),
                 items: [it], latest: it.createdAt ?? .distantPast)
    }

    /// موادُّ المكتبة (بلا سور القرآن) بطاقاتٍ — الأحدثُ أوّلاً.
    static func entries(_ items: [LibItem]) -> [LibEntry] {
        var groups: [String: [LibItem]] = [:]
        var keys: [String] = []
        for it in items where it.quranSura == 0 {
            let k = Arabic.normalize(it.title)
            if groups[k] == nil { keys.append(k) }
            groups[k, default: []].append(it)
        }
        var out: [LibEntry] = []
        for k in keys {
            let list = (groups[k] ?? []).sorted(by: newest)
            let audios = list.filter { $0.kind == "audio" }
            if audios.count > 1 {
                out.append(LibEntry(key: "series:" + k, type: .series, title: audios[0].title,
                                    author: audios.first { !$0.author.isEmpty }?.author ?? "",
                                    category: mainCategory(audios), items: audios, latest: audios[0].createdAt ?? .distantPast))
                list.filter { $0.kind != "audio" }.forEach { out.append(single($0)) }
                continue
            }
            var byKind: [String: LibItem] = [:]
            var extras: [LibItem] = []
            for i in list { if byKind[i.kind] == nil { byKind[i.kind] = i } else { extras.append(i) } }
            let formats = order.compactMap { byKind[$0] }
            if formats.count > 1 {
                let named = byKind["text"] ?? byKind["pdf"] ?? formats[0]
                let by = formats.first { !$0.author.isEmpty && $0.kind != "audio" } ?? formats.first { !$0.author.isEmpty }
                out.append(LibEntry(key: "work:" + k, type: .work, title: named.title, author: by?.author ?? "",
                                    category: mainCategory(formats), items: formats,
                                    latest: formats.compactMap(\.createdAt).max() ?? .distantPast))
            } else if let one = formats.first {
                out.append(single(one))
            }
            extras.forEach { out.append(single($0)) }
        }
        return out.sorted { $0.latest > $1.latest }
    }

    /// صيغُ المادّة التي فيها هذه — لأزرار «اقرأ · استمع · الملفّ» في صفحتها.
    static func formats(of id: String, in items: [LibItem]) -> [LibItem] {
        entries(items).first { $0.type == .work && $0.items.contains { $0.id == id } }?.items ?? []
    }

    static func series(of id: String, in items: [LibItem]) -> LibEntry? {
        entries(items).first { $0.type == .series && $0.items.contains { $0.id == id } }
    }

    static func inCat(_ id: String, _ items: [LibItem], _ entries: [LibEntry]) -> [LibEntry] {
        let rest = items.filter { $0.quranSura == 0 }
        switch id {
        case "videos": return rest.filter(isVideo).map(single)
        case "broadcasts": return rest.filter(\.broadcast).map(single)
        case "books":
            return rest.filter { $0.kind == "pdf" || ($0.kind == "text" && $0.category != awrad && $0.category != inshad) }.map(single)
        case "inshad": return entries.filter { $0.category == inshad }
        case "awrad": return entries.filter { $0.type != .series && $0.category == awrad }
        case "lessons":
            return entries.filter { e in
                e.type == .series || (e.category != inshad && e.category != awrad
                    && e.items.contains { $0.kind == "audio" || $0.kind == "link" })
            }
        default: return entries
        }
    }

    // MARK: التصفية والترتيب

    struct Pick: Identifiable { let id: String; let label: String }

    static let sorts = [Pick(id: "new", label: "الأحدث"), Pick(id: "old", label: "الأقدم"),
                        Pick(id: "alpha", label: "أبجديّاً"), Pick(id: "hits", label: "الأكثر فتحاً")]
    static let kinds = [Pick(id: "", label: "الكلّ"), Pick(id: "text", label: "نصوص"), Pick(id: "audio", label: "تسجيلات"),
                        Pick(id: "book", label: "كتب"), Pick(id: "video", label: "مرئيّات"), Pick(id: "series", label: "سلاسل"),
                        Pick(id: "broadcast", label: "بثٌّ مؤرشف"), Pick(id: "saved", label: "في الجهاز")]
    static let periods = [Pick(id: "", label: "كلّ الأوقات"), Pick(id: "week", label: "هذا الأسبوع"),
                          Pick(id: "month", label: "هذا الشهر"), Pick(id: "year", label: "هذه السنة"),
                          Pick(id: "range", label: "بين تاريخين")]

    struct Filters: Equatable {
        var kind = ""
        var topic = ""
        var author = ""
        var period = ""
        var from: Date?
        var to: Date?
        var active: Int { [kind, topic, author, period].filter { !$0.isEmpty }.count }
    }

    static func sort(_ list: [LibEntry], _ by: String) -> [LibEntry] {
        switch by {
        case "hits": return list.sorted { $0.hits > $1.hits }
        case "alpha": return list.map { ($0, Arabic.normalize($0.title)) }.sorted { $0.1 < $1.1 }.map { $0.0 }
        case "old": return list.sorted { $0.latest < $1.latest }
        default: return list.sorted { $0.latest > $1.latest }
        }
    }

    private static let titles = ["الشيخ", "الدكتور", "الامام", "السيد", "المربي", "الاستاذ"]

    /// «الشيخ فلان» و«فلان» واحد.
    static func authorKey(_ name: String) -> String {
        let n = Arabic.normalize(name)
        for t in titles where n.hasPrefix(t + " ") { return String(n.dropFirst(t.count + 1)) }
        return n
    }

    struct Author: Identifiable { let key: String; let name: String; let count: Int; var id: String { key } }

    static func authors(_ list: [LibEntry]) -> [Author] {
        let names = list.flatMap(\.items).map { $0.author.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
        return Dictionary(grouping: names, by: authorKey).map { k, all in
            let counts = Dictionary(grouping: all, by: { $0 }).mapValues(\.count)
            let best = counts.sorted { $0.value != $1.value ? $0.value > $1.value : $0.key.count < $1.key.count }[0].key
            return Author(key: k, name: best, count: all.count)
        }
        .sorted { $0.count != $1.count ? $0.count > $1.count : Arabic.normalize($0.name) < Arabic.normalize($1.name) }
    }

    static func topics(_ list: [LibEntry]) -> [String] {
        Array(Set(list.flatMap { $0.items.map(cat) })).sorted { Arabic.normalize($0) < Arabic.normalize($1) }
    }

    private static func span(_ f: Filters) -> (Date, Date) {
        let now = Date()
        switch f.period {
        case "week": return (now.addingTimeInterval(-7 * 86400), .distantFuture)
        case "month": return (now.addingTimeInterval(-31 * 86400), .distantFuture)
        case "year": return (now.addingTimeInterval(-366 * 86400), .distantFuture)
        case "range":
            let c = Calendar.current
            return (f.from.map { c.startOfDay(for: $0) } ?? .distantPast,
                    f.to.map { c.startOfDay(for: $0).addingTimeInterval(86399) } ?? .distantFuture)
        default: return (.distantPast, .distantFuture)
        }
    }

    static func filter(_ list: [LibEntry], _ f: Filters, _ term: String) -> [LibEntry] {
        let (a, b) = span(f)
        let t = Arabic.normalize(term)
        if t.isEmpty && f.active == 0 { return list }
        return list.filter { e in
            if f.kind == "series" && e.type != .series { return false }
            return e.items.contains { i in
                let kindOk: Bool
                switch f.kind {
                case "text": kindOk = i.kind == "text"
                case "audio": kindOk = i.kind == "audio"
                case "book": kindOk = i.kind == "pdf"
                case "video": kindOk = i.kind == "link"
                case "broadcast": kindOk = i.broadcast
                case "saved": kindOk = Saved.file(i) != nil
                default: kindOk = true
                }
                guard kindOk else { return false }
                if !f.topic.isEmpty && cat(i) != f.topic { return false }
                if !f.author.isEmpty && authorKey(i.author) != f.author { return false }
                let d = i.createdAt ?? .distantPast
                if d < a || d > b { return false }
                return t.isEmpty || Arabic.normalize("\(i.title) \(i.author) \(i.category) \(i.description)").contains(t)
            }
        }
    }

    // MARK: أين وقف

    static func pct(_ it: LibItem) -> Double {
        var v = it.pct
        if it.kind == "audio" && it.duration > 0 { v = max(v, Double(it.seconds) / Double(it.duration)) }
        if it.kind == "pdf" && it.pages > 0 { v = max(v, Double(it.page) / Double(it.pages)) }
        return min(1, max(0, v))
    }

    static func done(_ it: LibItem) -> Bool { pct(it) >= doneAt }

    static func started(_ it: LibItem) -> Bool {
        it.quranSura == 0 && it.progressAt != nil && !done(it) && (pct(it) > 0.02 || it.seconds > 30 || it.page > 1)
    }

    static func unfinished(_ items: [LibItem]) -> [LibItem] {
        items.filter(started).sorted { ($0.progressAt ?? .distantPast) > ($1.progressAt ?? .distantPast) }
    }

    static func whereLeft(_ it: LibItem) -> String {
        if !started(it) { return "" }
        if it.kind == "audio" { return "وقفتَ عند \u{2066}\(Audio.clock(Double(it.seconds)))\u{2069}" }
        if it.page > 1 { return "وقفتَ عند صفحة \(num(it.page))" }
        return "قرأتَ \(num(Int((pct(it) * 100).rounded())))٪"
    }

    // MARK: كلماتُ العرض

    private static let formatter: NumberFormatter = {
        let f = NumberFormatter()
        f.locale = Locale(identifier: "ar_EG@numbers=arab")
        f.numberStyle = .decimal
        f.usesGroupingSeparator = false
        return f
    }()

    static func num(_ n: Int) -> String { formatter.string(from: NSNumber(value: n)) ?? "\(n)" }

    private static func few(_ n: Int) -> Bool { (3...10).contains(n % 100) }

    static func itemsWord(_ n: Int) -> String {
        if n == 0 { return "لا موادّ بعد" }
        if n == 1 { return "مادّة واحدة" }
        if n == 2 { return "مادّتان" }
        return "\(num(n)) \(few(n) ? "موادّ" : "مادّة")"
    }

    static func resultsWord(_ n: Int) -> String {
        if n == 1 { return "نتيجةٌ واحدة" }
        if n == 2 { return "نتيجتان" }
        return "\(num(n)) \(few(n) ? "نتائج" : "نتيجة")"
    }

    /// «حلقة واحدة» و«حلقتان» و«٣ حلقات» و«١١ حلقة».
    static func episodes(_ n: Int) -> String {
        if n == 1 { return "حلقة واحدة" }
        if n == 2 { return "حلقتان" }
        return "\(num(n)) \(few(n) ? "حلقات" : "حلقة")"
    }

    static func readingSize(_ it: LibItem) -> String {
        if it.kind == "text" && it.size > 0 {
            let n = max(1, Int((Double(it.size) / 5 / 200).rounded()))
            if n == 1 { return "دقيقة قراءة" }
            if n == 2 { return "دقيقتا قراءة" }
            return "\(num(n)) \(n <= 10 ? "دقائق" : "دقيقة") قراءة"
        }
        if it.kind == "pdf" && it.pages > 0 {
            let n = it.pages
            if n == 1 { return "صفحة واحدة" }
            if n == 2 { return "صفحتان" }
            return "\(num(n)) \(few(n) ? "صفحات" : "صفحة")"
        }
        return ""
    }

    private static func date(_ d: Date, weekday: Bool) -> String {
        let f = DateFormatter()
        f.locale = Locale(identifier: "ar_EG@numbers=arab")
        f.calendar = Calendar(identifier: .gregorian)
        let c = Calendar.current
        let same = c.component(.year, from: d) == c.component(.year, from: Date())
        f.dateFormat = (weekday ? "EEEE، " : "") + "d MMMM" + (same ? "" : " yyyy")
        return f.string(from: d)
    }

    /// «١١ ديسمبر».
    static func dayMonth(_ d: Date) -> String { date(d, weekday: false) }

    /// «الجمعة، ١١ ديسمبر» — عنوانُ الحلقة في سلسلتها.
    static func weekdayDate(_ d: Date) -> String { date(d, weekday: true) }

    /// جديدةٌ ما لم يمضِ عليها عشرةُ أيّام.
    static func fresh(_ d: Date?, days: Double = 10) -> Bool {
        guard let d else { return false }
        return Date().timeIntervalSince(d) < days * 86400
    }
}
