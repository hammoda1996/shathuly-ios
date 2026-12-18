import Foundation

// MARK: - المكتبةُ موادَّ لا ملفّات — كـ`lib/libraryEntries.ts` في الموقع (2.124)

/// بطاقةٌ في المكتبة: مادّةٌ مفردة، أو مادّةٌ بصيغها («حزب البحر» نصّاً وتسجيلاً وملفّاً)،
/// أو سلسلةُ تسجيلاتٍ بعنوانٍ واحد («مجلس مرسين»). والجمعُ في العرض وحدَه:
/// كلُّ صيغةٍ مادّتُها في الخادم، تُعدَّل وتُحذف كما كانت.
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

/// رفوفُ المكتبة — ولكلّ بطاقةٍ رفٌّ واحد.
enum LibShelf: String, CaseIterable, Identifiable {
    case awrad, lessons, books, inshad

    var id: String { rawValue }

    var title: String {
        switch self {
        case .awrad: return "الأوراد والأذكار"
        case .lessons: return "دروسٌ ومجالس"
        case .books: return "الكتب"
        case .inshad: return "الإنشاد"
        }
    }

    var chip: String {
        switch self {
        case .awrad: return "الأوراد"
        case .lessons: return "الدروس"
        case .books: return "الكتب"
        case .inshad: return "الإنشاد"
        }
    }

    var note: String {
        switch self {
        case .awrad: return "أورادُ الطريقة وأذكارُها: نصّاً يُقرأ، وتسجيلاً يُسمع، وملفّاً يُحفظ"
        case .lessons: return "سلاسلُ المجالس بحلقاتها، والدروسُ المسجّلة وروابطُها"
        case .books: return "كتبٌ تُقرأ في الملتقى نفسِه"
        case .inshad: return "القصائدُ والمجالسُ المُنشَدة"
        }
    }
}

enum LibGroup {
    static let order = ["text", "audio", "pdf", "link"]

    static func action(_ kind: String) -> String {
        ["text": "اقرأ", "audio": "استمع", "pdf": "الملفّ", "link": "الرابط"][kind] ?? "افتح"
    }

    static func label(_ kind: String) -> String {
        ["text": "نصّ", "audio": "استماع", "pdf": "ملفّ", "link": "رابط"][kind] ?? ""
    }

    static func noun(_ kind: String) -> String {
        ["text": "النصّ", "audio": "التسجيل", "pdf": "الملفّ", "link": "الرابط"][kind] ?? "المادّة"
    }

    /// العنوانُ موحَّداً — «اذكار» و«أذكار» واحد، والمسافاتُ المكرَّرة واحدة.
    static func key(_ title: String) -> String {
        Arabic.normalize(title).split(whereSeparator: \.isWhitespace).joined(separator: " ")
    }

    private static func newest(_ a: LibItem, _ b: LibItem) -> Bool {
        (a.createdAt ?? .distantPast) > (b.createdAt ?? .distantPast)
    }

    /// البابُ الغالب — وعند التساوي بابُ أحدثها.
    private static func mainCategory(_ list: [LibItem]) -> String {
        var count: [String: Int] = [:]
        for i in list { count[i.category.isEmpty ? "عام" : i.category, default: 0] += 1 }
        var best = list[0].category.isEmpty ? "عام" : list[0].category, n = 0
        for i in list.sorted(by: newest) {
            let c = i.category.isEmpty ? "عام" : i.category
            if (count[c] ?? 0) > n { best = c; n = count[c] ?? 0 }
        }
        return best
    }

    private static func single(_ it: LibItem) -> LibEntry {
        LibEntry(key: "one:" + it.id, type: .single, title: it.title, author: it.author,
                 category: it.category.isEmpty ? "عام" : it.category, items: [it],
                 latest: it.createdAt ?? .distantPast)
    }

    /// موادُّ المكتبة (بلا سور القرآن) بطاقاتٍ — الأحدثُ أوّلاً.
    static func entries(_ items: [LibItem]) -> [LibEntry] {
        var groups: [String: [LibItem]] = [:]
        var keys: [String] = []
        for it in items where it.quranSura == 0 {
            let k = key(it.title)
            if groups[k] == nil { keys.append(k) }
            groups[k, default: []].append(it)
        }
        var out: [LibEntry] = []
        for k in keys {
            let list = (groups[k] ?? []).sorted(by: newest)
            let audios = list.filter { $0.kind == "audio" }
            if audios.count > 1 {
                out.append(LibEntry(key: "series:" + k, type: .series, title: audios[0].title,
                                    author: audios.first(where: { !$0.author.isEmpty })?.author ?? "",
                                    category: mainCategory(audios), items: audios,
                                    latest: audios[0].createdAt ?? .distantPast))
                list.filter { $0.kind != "audio" }.forEach { out.append(single($0)) }
                continue
            }
            /* صيغةٌ واحدةٌ من كلّ نوع — والمكرَّرُ من النوع نفسِه يبقى بطاقةً وحدَه */
            var byKind: [String: LibItem] = [:]
            var extras: [LibItem] = []
            for i in list { if byKind[i.kind] == nil { byKind[i.kind] = i } else { extras.append(i) } }
            let formats = order.compactMap { byKind[$0] }
            if formats.count > 1 {
                let named = byKind["text"] ?? byKind["pdf"] ?? formats[0]
                let author = formats.first(where: { !$0.author.isEmpty && $0.kind != "audio" })?.author
                    ?? formats.first(where: { !$0.author.isEmpty })?.author ?? ""
                out.append(LibEntry(key: "work:" + k, type: .work, title: named.title, author: author,
                                    category: mainCategory(formats), items: formats,
                                    latest: formats.sorted(by: newest)[0].createdAt ?? .distantPast))
            } else if let one = formats.first {
                out.append(single(one))
            }
            extras.forEach { out.append(single($0)) }
        }
        return out.sorted { $0.latest > $1.latest }
    }

    /// رفُّ البطاقة: السلسلةُ في الدروس، ثمّ بابا الإنشاد والأوراد كما اختارهما المشرف،
    /// وما سواهما: ما يُقرأ في الكتب، وما يُسمع أو يُفتح رابطاً في الدروس.
    static func shelf(_ e: LibEntry) -> LibShelf {
        if e.type == .series { return .lessons }
        if e.category == "إنشاد" { return .inshad }
        if e.category == "الأوراد والأذكار" { return .awrad }
        if e.items.contains(where: { $0.kind == "pdf" || $0.kind == "text" }) { return .books }
        return .lessons
    }

    static func sorted(_ list: [LibEntry], by: String) -> [LibEntry] {
        switch by {
        case "hits": return list.sorted { $0.hits > $1.hits }
        case "alpha": return list.sorted { Arabic.normalize($0.title) < Arabic.normalize($1.title) }
        default: return list.sorted { $0.latest > $1.latest }
        }
    }

    static func matches(_ e: LibEntry, _ term: String) -> Bool {
        e.items.contains { Arabic.contains("\($0.title) \($0.author) \($0.category) \($0.description)", term) }
    }

    /// صيغُ المادّة التي فيها هذه — لأزرار «اقرأ · استمع · الملفّ» في صفحتها.
    static func formats(of id: String, in items: [LibItem]) -> [LibItem] {
        entries(items).first { $0.type == .work && $0.items.contains { $0.id == id } }?.items ?? []
    }

    /// سلسلةُ التسجيل — لرابط «حلقات المجلس» في صفحته.
    static func series(of id: String, in items: [LibItem]) -> LibEntry? {
        entries(items).first { $0.type == .series && $0.items.contains { $0.id == id } }
    }

    // MARK: كلماتُ العرض

    static func num(_ n: Int) -> String {
        let f = NumberFormatter()
        f.locale = Locale(identifier: "ar")
        return f.string(from: NSNumber(value: n)) ?? "\(n)"
    }

    /// «حلقة واحدة» و«حلقتان» و«٣ حلقات» و«١١ حلقة».
    static func episodes(_ n: Int) -> String {
        if n == 1 { return "حلقة واحدة" }
        if n == 2 { return "حلقتان" }
        if (3...10).contains(n) { return "\(num(n)) حلقات" }
        return "\(num(n)) حلقة"
    }

    private static func date(_ d: Date, weekday: Bool) -> String {
        let f = DateFormatter()
        f.locale = Locale(identifier: "ar")
        let sameYear = Calendar.current.component(.year, from: d) == Calendar.current.component(.year, from: Date())
        f.setLocalizedDateFormatFromTemplate((weekday ? "EEEE " : "") + "d MMMM" + (sameYear ? "" : " y"))
        return f.string(from: d)
    }

    /// «١١ ديسمبر».
    static func dayMonth(_ d: Date) -> String { date(d, weekday: false) }

    /// «الجمعة ١١ ديسمبر» — عنوانُ الحلقة في سلسلتها.
    static func weekdayDate(_ d: Date) -> String { date(d, weekday: true) }

    /// «نصّ · استماع · ملفّ» — صيغُ البطاقة في سطرها.
    static func formatsLine(_ e: LibEntry) -> String {
        if e.type == .series { return episodes(e.items.count) }
        return e.items.map { label($0.kind) }.joined(separator: " · ")
    }

    /// جديدةٌ ما لم يمضِ عليها عشرةُ أيّام.
    static func fresh(_ d: Date, days: Double = 10) -> Bool {
        Date().timeIntervalSince(d) < days * 86400
    }
}
