import Foundation

// MARK: - مزامنةُ الكلمات مع التسجيل — كـ`WordSync.kt` و`FollowMarks.kt`

/// فقراتُ النصّ كما يقطّعها القارئ في الموقع وأندرويد — والعلاماتُ والكلماتُ تُعدّ عليها.
struct TextBlock {
    let heading: Bool
    let text: String

    static func parse(_ body: String) -> [TextBlock] {
        let clean = body.replacingOccurrences(of: "\r\n", with: "\n").replacingOccurrences(of: "\r", with: "\n")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        if clean.isEmpty { return [] }
        let chunks = clean.contains("\n\n") ? clean.components(separatedBy: "\n\n") : clean.components(separatedBy: "\n")
        return chunks.map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty }.map { t in
            let short = !t.contains("\n") && t.utf16.count <= 60
            let ends = t.last.map { ".،,:؛!?؟".contains($0) } ?? false
            return TextBlock(heading: short && !ends, text: t)
        }
    }
}

/// متى تُتلى كلُّ كلمة: صفوفٌ مرتّبةٌ [من، إلى، رقمُ الكلمة] — والمكرَّرُ يتكرّر صفُّه.
final class WordTimes {
    struct Loc { let block: Int; let start: Int; let end: Int }

    private let from: [Double]
    private let to: [Double]
    private let word: [Int]
    let at: [Loc]

    private init(from: [Double], to: [Double], word: [Int], at: [Loc]) {
        self.from = from
        self.to = to
        self.word = word
        self.at = at
    }

    /// آخرُ صفٍّ بدأ قبل هذه اللحظة، أو −١.
    func row(at t: Double) -> Int {
        var lo = 0, hi = from.count
        while lo < hi {
            let mid = (lo + hi) / 2
            if from[mid] <= t { lo = mid + 1 } else { hi = mid }
        }
        return lo - 1
    }

    func wordOf(_ row: Int) -> Int { word[row] }

    func part(_ row: Int, _ t: Double) -> Double { min(1, max(0, (t - from[row]) / (to[row] - from[row]))) }

    /// الكلمةُ التي تُتلى الآن — تبقى ملوّنةً ١٫٢ ثانيةً بعدها ما لم تبدأ غيرُها.
    func word(at t: Double) -> Int {
        let i = row(at: t)
        if i < 0 { return -1 }
        if t <= to[i] { return word[i] }
        if i + 1 < word.count && word[i + 1] == word[i] { return -1 }
        return t <= to[i] + 1.2 ? word[i] : -1
    }

    /// متى تُتلى هذه الكلمة — والمكرَّرةُ في مرّتها الجارية أوّلاً.
    func time(of w: Int, near t: Double) -> Double? {
        let here = row(at: t)
        var found = -1
        if here >= 0 {
            var a = here
            while a > 0 && word[a - 1] < word[a] { a -= 1 }
            var b = here
            while b + 1 < word.count && word[b + 1] > word[b] { b += 1 }
            for i in a...b where word[i] == w { found = i; break }
        }
        if found < 0 { found = word.firstIndex(of: w) ?? -1 }
        return found < 0 ? nil : from[found] + 0.01
    }

    private static func letter(_ c: UInt16) -> Bool {
        switch c {
        case 0x0620...0x063F, 0x0641...0x064A, 0x066E, 0x066F, 0x0671...0x06D3, 0x06D5,
             0xFB50...0xFBB1, 0xFBD3...0xFD3D, 0xFD50...0xFDFB, 0xFE70...0xFEFC: return true
        default: return false
        }
    }

    private static func mark(_ c: UInt16) -> Bool {
        switch c {
        case 0x0640, 0x0610...0x061A, 0x064B...0x065F, 0x0670, 0x06D6...0x06DC, 0x06DF...0x06E8, 0x06EA...0x06ED: return true
        default: return false
        }
    }

    private static func blank(_ c: UInt16) -> Bool {
        switch c {
        case 0x20, 0x09...0x0D, 0x1C...0x1F, 0xA0, 0x1680, 0x2000...0x200A, 0x2028, 0x2029, 0x202F, 0x205F, 0x3000, 0xFEFF: return true
        default: return false
        }
    }

    /// مواضعُ الكلمات في الفقرات — الكلمةُ ما بين فراغين وفيه حرفٌ عربيّ.
    static func locate(_ blocks: [String]) -> [Loc] {
        var out: [Loc] = []
        for (b, text) in blocks.enumerated() {
            let t = Array(text.utf16)
            var i = 0
            while i < t.count {
                if blank(t[i]) { i += 1; continue }
                var j = i, first = -1, last = -1
                while j < t.count && !blank(t[j]) {
                    if letter(t[j]) {
                        if first < 0 { first = j }
                        last = j
                    }
                    j += 1
                }
                if first >= 0 {
                    var e = last + 1
                    while e < j && mark(t[e]) { e += 1 }
                    out.append(Loc(block: b, start: first, end: e))
                }
                i = j
            }
        }
        return out
    }

    static func parse(_ raw: String, _ blocks: [String]) -> WordTimes? {
        guard !raw.isEmpty, let o = (try? JSONSerialization.jsonObject(with: Data(raw.utf8))) as? JSON,
              let rows = o["rows"] as? [Any] else { return nil }
        let at = locate(blocks)
        guard (o["n"] as? NSNumber)?.intValue == at.count else { return nil }
        var list: [(Double, Double, Int)] = []
        for r in rows {
            guard let r = r as? [Any], r.count >= 3, let f = (r[0] as? NSNumber)?.doubleValue,
                  let e = (r[1] as? NSNumber)?.doubleValue, let w = (r[2] as? NSNumber)?.intValue,
                  e > f, at.indices.contains(w) else { continue }
            list.append((f, e, w))
        }
        if list.isEmpty { return nil }
        list.sort { $0.0 < $1.0 }
        return WordTimes(from: list.map { $0.0 }, to: list.map { $0.1 }, word: list.map { $0.2 }, at: at)
    }
}

/// علاماتُ تحرّك النصّ: مشتركةٌ يضعها المشرف لكلّ من يستمع، وشخصيّةٌ يصنعها سحبُ القارئ بيده.
final class FollowMarks: ObservableObject {
    struct Point: Equatable { let t: Double; let c: Int }

    let itemId: String
    let blocks: [String]
    let paras: [TextBlock]
    let starts: [Int]
    let lens: [Int]
    let len: Int

    private(set) var sharedRaw: String
    private(set) var shared: [Point]
    private var personal: [Point] = []
    private var sig: String
    private(set) var words: WordTimes?
    private var wordsRaw = ""
    private var history: [[Point]] = []
    private(set) var effective: [Point] = []

    @Published var canManage = false
    @Published private(set) var draft: [Point]?
    @Published var note = ""
    @Published var saving = false

    init(itemId: String, paras: [TextBlock], raw: String, words: String) {
        self.itemId = itemId
        self.paras = paras
        let blocks = paras.map(\.text)
        self.blocks = blocks
        var s: [Int] = [], l: [Int] = [], n = 0
        for b in blocks {
            s.append(n)
            l.append(b.utf16.count)
            n += b.utf16.count
        }
        starts = s
        lens = l
        len = n
        sharedRaw = raw
        shared = Self.parse(raw, n)
        sig = Self.hash(raw)
        personal = loadPersonal()
        effective = shared.isEmpty ? personal : shared
        setWords(words)
    }

    var syncing: Bool { draft != nil }
    var canUndo: Bool { !history.isEmpty }
    var worded: Bool { words != nil }
    /// في أثناء الضبط يجري النصُّ بالعلامات ليراها المشرف.
    var liveWords: WordTimes? { syncing ? nil : words }

    func setWords(_ raw: String) {
        if raw == wordsRaw { return }
        wordsRaw = raw
        words = WordTimes.parse(raw, blocks)
        objectWillChange.send()
    }

    func setShared(_ raw: String) {
        if raw == sharedRaw { return }
        sharedRaw = raw
        shared = Self.parse(raw, len)
        sig = Self.hash(raw)
        personal = loadPersonal()
        if !syncing { effective = shared.isEmpty ? personal : shared }
        objectWillChange.send()
    }

    /// موضعُ القارئ في النصّ (بالحروف) عند هذه اللحظة.
    func char(at t: Double, total: Double) -> Double {
        if len <= 0 { return 0 }
        var t0 = 0.0, c0 = 0.0
        for m in effective {
            if t <= m.t { return m.t <= t0 ? Double(m.c) : c0 + (t - t0) * (Double(m.c) - c0) / (m.t - t0) }
            t0 = m.t
            c0 = Double(m.c)
        }
        let end = max(total, t0)
        if end <= t0 { return c0 }
        return min(Double(len), max(0, c0 + (t - t0) * (Double(len) - c0) / (end - t0)))
    }

    func block(of c: Double) -> Int {
        var lo = 0, hi = starts.count - 1
        while lo < hi {
            let mid = (lo + hi + 1) / 2
            if Double(starts[mid]) <= c { lo = mid } else { hi = mid - 1 }
        }
        return max(0, lo)
    }

    /// سحب القارئُ النصَّ إلى موضعه — فيُتابع منه (ما لم يضبطه المشرف).
    func correct(_ t: Double, _ c: Int) {
        if syncing || !shared.isEmpty || worded { return }
        personal = Self.add(personal, Self.round1(t), c)
        savePersonal()
        effective = personal
    }

    // MARK: ضبطُ المشرف

    func startSync() {
        history = []
        note = ""
        effective = shared
        draft = shared
    }

    func stopSync() {
        history = []
        effective = shared.isEmpty ? personal : shared
        draft = nil
    }

    func tap(_ t: Double, _ c: Int) { if let d = draft { change(Self.add(d, Self.round1(t), c)) } }

    func remove(_ i: Int) {
        guard var d = draft, d.indices.contains(i) else { return }
        d.remove(at: i)
        change(d)
    }

    func clearAll() { change([]) }

    func undo() {
        guard let last = history.popLast() else { return }
        effective = last
        note = ""
        draft = last
    }

    private func change(_ next: [Point]) {
        guard let d = draft else { return }
        history.append(d)
        effective = next
        note = ""
        draft = next
    }

    @MainActor
    func save() async {
        guard let d = draft, !saving else { return }
        saving = true
        note = ""
        defer { saving = false }
        let marks: [[Any]] = d.map { [($0.t * 10).rounded() / 10, $0.c] }
        let body: JSON = ["len": len, "marks": marks]
        do {
            let o = try await Net.send("PUT", "/api/library/\(itemId)/follow", body)
            personal = []
            Keep.put(personalKey, "")
            setShared(o.isNull("follow_marks") ? "" : o.str("follow_marks"))
            history = []
            effective = shared
            draft = nil
            note = d.isEmpty ? "✓ مُحي الضبط — يجري النصُّ على قدر طوله." : "✓ حُفظ الضبط — يجري النصُّ به عند كلّ من يستمع."
        } catch {
            note = Net.message(error)
        }
    }

    /// أوّلُ ما عند العلامة من كلام — يُقرأ مع زرّها.
    func snippet(_ c: Int) -> String {
        let i = block(of: Double(c))
        guard blocks.indices.contains(i) else { return "" }
        let t = blocks[i] as NSString
        let s = t.substring(from: min(max(0, c - starts[i]), t.length)).trimmingCharacters(in: .whitespacesAndNewlines)
        return s.count > 28 ? String(s.prefix(28)) + "…" : s
    }

    // MARK: داخليّ

    private var personalKey: String { "follow_p_" + itemId }

    private func loadPersonal() -> [Point] {
        let raw = Keep.get(personalKey)
        guard !raw.isEmpty, let o = (try? JSONSerialization.jsonObject(with: Data(raw.utf8))) as? JSON,
              o.str("sig") == sig, o.int("len") == len else { return [] }
        return Self.tidy(Self.points(o["marks"], 1, .max))
    }

    private func savePersonal() {
        let marks: [[Any]] = personal.prefix(200).map { [($0.t * 10).rounded() / 10, $0.c] }
        let o: JSON = ["sig": sig, "len": len, "marks": marks]
        if let d = try? JSONSerialization.data(withJSONObject: o), let s = String(data: d, encoding: .utf8) { Keep.put(personalKey, s) }
    }

    private static func round1(_ t: Double) -> Double { (t * 10).rounded() / 10 }

    private static func tidy(_ ms: [Point]) -> [Point] {
        var out: [Point] = []
        for m in ms.sorted(by: { $0.t < $1.t }) {
            if let last = out.last, m.t <= last.t || m.c < last.c { continue }
            out.append(m)
        }
        return out
    }

    private static func add(_ ms: [Point], _ t: Double, _ c: Int) -> [Point] {
        tidy(ms.filter { m in abs(m.t - t) >= 1.5 && !(m.t < t && m.c > c) && !(m.t > t && m.c < c) } + [Point(t: t, c: c)])
    }

    private static func points(_ a: Any?, _ k: Double, _ len: Int) -> [Point] {
        ((a as? [Any]) ?? []).compactMap { m in
            guard let m = m as? [Any], m.count >= 2, let t = (m[0] as? NSNumber)?.doubleValue,
                  let c = (m[1] as? NSNumber)?.doubleValue else { return nil }
            return Point(t: t, c: min(len, max(0, Int((c * k).rounded()))))
        }
    }

    private static func parse(_ raw: String, _ len: Int) -> [Point] {
        guard !raw.isEmpty, len > 0, let o = (try? JSONSerialization.jsonObject(with: Data(raw.utf8))) as? JSON else { return [] }
        let was = o.int("len")
        return tidy(points(o["marks"], was > 0 ? Double(len) / Double(was) : 1, len))
    }

    private static func hash(_ s: String) -> String {
        var h: Int32 = 5381
        for u in s.utf16 { h = (h &<< 5) &+ h &+ Int32(u) }
        return "\(s.utf16.count).\(UInt32(bitPattern: h))"
    }
}
