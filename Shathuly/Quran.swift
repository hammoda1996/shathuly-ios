import SwiftUI
import UIKit

// MARK: - نصُّ القرآن مع التطبيق — كـ`QuranBundle.kt` (انظر `Quran/README.txt`)

enum QuranBundle {
    static func body(_ sura: Int) -> String { read(sura, "") }
    static func hafs(_ sura: Int) -> String { read(sura, ".hafs") }

    private static func read(_ sura: Int, _ kind: String) -> String {
        guard (1...114).contains(sura),
              let u = Bundle.main.url(forResource: String(format: "%03d", sura) + kind, withExtension: "txt", subdirectory: "Quran")
        else { return "" }
        return (try? String(contentsOf: u, encoding: .utf8)) ?? ""
    }
}

// MARK: - البحثُ في الآيات بلا شبكة — كـ`QuranLocal.kt`

actor QuranLocal {
    static let shared = QuranLocal()

    struct Found { let sura: Int; let ayah: Int; let text: String }
    private struct Row { let found: Found; let keys: [NSString] }
    private var index: [Row] = []

    /// يُسقط الحركاتِ وعلاماتِ الوقف ويوحّد الهمزاتِ والتاء — كقاعدة الموقع.
    static func normalize(_ s: String, dagger: Bool) -> String {
        var a = String.UnicodeScalarView()
        for c in s.unicodeScalars {
            switch c.value {
            case 0x06E7: a.append("ي")
            case 0x0610...0x061A, 0x064B...0x065F, 0x06D6...0x06ED, 0x0640, 0x08D3...0x08FF: break
            default: a.append(c)
            }
        }
        let t = String(a)
            .replacingOccurrences(of: "\u{0648}\u{0670}", with: "ا", options: .literal)
            .replacingOccurrences(of: "\u{0649}\u{0670}", with: "\u{0649}", options: .literal)
            .replacingOccurrences(of: "\u{0670}", with: dagger ? "ا" : "", options: .literal)
        var b = String.UnicodeScalarView()
        var space = true
        for c in t.unicodeScalars {
            if c.properties.isWhitespace {
                if !space { b.append(" ") }
                space = true
                continue
            }
            switch c.value {
            case 0x0671, 0x0623, 0x0625, 0x0622: b.append("ا")
            case 0x0624: b.append("و")
            case 0x0626, 0x0649: b.append("ي")
            case 0x0629: b.append("ه")
            case 0x0621: continue
            default: b.append(c)
            }
            space = false
        }
        return String(b).trimmingCharacters(in: .whitespaces)
    }

    private func build() {
        guard index.isEmpty else { return }
        for sura in 1...114 {
            let body = QuranBundle.body(sura)
            if body.isEmpty { continue }
            /* الآياتُ بعد البسملة، وكلٌّ يُختم برقمه بين القوسين المزخرفين */
            let ayat = SuraText.split(body).ayat
            var text = "", num = 0, inside = false
            for c in ayat.unicodeScalars {
                switch c.value {
                case 0xFD3F: inside = true; num = 0
                case 0xFD3E:
                    inside = false
                    let t = text.trimmingCharacters(in: .whitespacesAndNewlines)
                    if !t.isEmpty {
                        let keys = [Self.normalize(t, dagger: true), Self.normalize(t, dagger: false)]
                        index.append(Row(found: Found(sura: sura, ayah: num, text: t),
                                         keys: (keys + keys.map { $0.replacingOccurrences(of: " ", with: "") }).map { $0 as NSString }))
                    }
                    text = ""
                default:
                    if inside, (0x0660...0x0669).contains(c.value) { num = num * 10 + Int(c.value - 0x0660) } else if !inside { text.unicodeScalars.append(c) }
                }
            }
        }
    }

    func warm() { build() }

    func search(_ q: String, limit: Int = 60) -> (hits: [Found], total: Int) {
        let n = Self.normalize(q, dagger: true)
        let ns = n.replacingOccurrences(of: " ", with: "")
        guard ns.utf16.count >= 2 else { return ([], 0) }
        build()
        var out: [Found] = [], total = 0
        for r in index {
            let hit = r.keys[0].range(of: n, options: .literal).location != NSNotFound
                || r.keys[1].range(of: n, options: .literal).location != NSNotFound
                || r.keys[2].range(of: ns, options: .literal).location != NSNotFound
                || r.keys[3].range(of: ns, options: .literal).location != NSNotFound
            guard hit else { continue }
            total += 1
            if out.count < limit { out.append(r.found) }
        }
        return (out, total)
    }
}

// MARK: - «ختمتي» — كـ`Khatma.kt` (`/api/me/khatma`)

struct Khatma: Codable, Equatable {
    var sura: Int
    var pos: Double
    var completed: Int
    /// لحظةُ آخر حفظٍ في الجهاز (ملّي ثانية).
    var at: Int64
    var dirty = false

    private static let pages = 604
    private static let first = [
        0, 1, 2, 50, 77, 106, 128, 151, 177, 187, 208, 221, 235, 249, 255, 262, 267, 282, 293, 305,
        312, 322, 332, 342, 350, 359, 367, 377, 385, 396, 404, 411, 415, 418, 428, 434, 440, 446,
        453, 458, 467, 477, 483, 489, 496, 499, 502, 507, 511, 515, 518, 520, 523, 526, 528, 531,
        534, 537, 542, 545, 549, 551, 553, 554, 556, 558, 560, 562, 564, 566, 568, 570, 572, 574,
        575, 577, 578, 580, 582, 583, 585, 586, 587, 587, 589, 590, 591, 591, 592, 593, 594, 595,
        595, 596, 596, 597, 597, 598, 598, 599, 599, 600, 600, 601, 601, 601, 602, 602, 602, 603,
        603, 603, 604, 604, 604,
    ]

    /// كم مضى من المصحف — بصفحات مصحف المدينة.
    var progress: Double {
        let s = min(114, max(1, sura)), p = min(1, max(0, pos))
        let start = Self.first[s]
        let end = s < 114 ? max(Self.first[s + 1], start + 1) : Self.pages + 1
        return min(1, max(0, (Double(start - 1) + p * Double(end - start)) / Double(Self.pages)))
    }

    static func server(_ o: JSON?) -> Khatma? {
        guard let o, (1...114).contains(o.int("sura")) else { return nil }
        let at = Clock.parse(o.str("updated_at")).map { Int64($0.timeIntervalSince1970 * 1000) } ?? 0
        return Khatma(sura: o.int("sura"), pos: (o["pos"] as? NSNumber)?.doubleValue ?? 0, completed: o.int("completed"), at: at)
    }

    static func now() -> Int64 { Int64(Date().timeIntervalSince1970 * 1000) }
}

/// تُحفظ في الجهاز في الحال ثمّ تُرسل — فتُقرأ الختمةُ بلا شبكة.
@MainActor
final class Khatmas: ObservableObject {
    static let shared = Khatmas()
    @Published private(set) var khatma: Khatma?
    private var later: Task<Void, Never>?
    private var asked = Date.distantPast
    private static let key = "quran_khatma"

    private init() {
        if Demo.on { khatma = Khatma(sura: 2, pos: 0.3, completed: 1, at: 0); return }
        khatma = try? JSONDecoder().decode(Khatma.self, from: Data(Keep.get(Self.key).utf8))
    }

    private func keep(_ k: Khatma?) {
        khatma = k
        Keep.put(Self.key, k.flatMap { try? JSONEncoder().encode($0) }.flatMap { String(data: $0, encoding: .utf8) } ?? "")
    }

    /// عند الخروج من الحساب.
    func forget() {
        later?.cancel()
        khatma = nil
        asked = .distantPast
    }

    func refreshIfStale() async {
        guard Date().timeIntervalSince(asked) > 30 else { return }
        asked = Date()
        await refresh()
    }

    func refresh() async {
        if Demo.on { return }
        let sent = khatma
        let got: JSON?
        if let sent, sent.dirty {
            got = try? await Net.send("PUT", "/api/me/khatma", ["sura": sent.sura, "pos": sent.pos, "at": sent.at])
        } else {
            got = try? await Net.get("/api/me/khatma")
        }
        guard let got else { return }
        /* قرأ أكثرَ في أثناء الإرسال — فيبقى ما عنده */
        if let now = khatma, now.dirty, now.at != sent?.at { return }
        keep(Khatma.server(got.obj("khatma")))
    }

    func save(_ sura: Int, _ pos: Double) {
        if let old = khatma, old.sura == sura, abs(old.pos - pos) < 0.004 { return }
        keep(Khatma(sura: sura, pos: pos, completed: khatma?.completed ?? 0, at: Khatma.now(), dirty: true))
        later?.cancel()
        later = Task { [weak self] in
            try? await Task.sleep(nanoseconds: 2_500_000_000)
            if !Task.isCancelled { await self?.refresh() }
        }
    }

    /// أتمّ المصحف — وتبدأ ختمةٌ جديدة. ويُرجع سببَ الإخفاق أو لا شيء.
    func finish() async -> String? {
        later?.cancel()
        do {
            _ = try await Net.send("PUT", "/api/me/khatma", ["sura": 114, "pos": 1, "at": Khatma.now()])
            let o = try await Net.send("POST", "/api/me/khatma", ["action": "finish"])
            guard let k = Khatma.server(o.obj("khatma")) else { return "تعذّر الحفظ" }
            keep(k)
            return nil
        } catch { return Net.message(error) }
    }
}

// MARK: - نصُّ السورة منسَّقاً

/// نصٌّ جاهزٌ بتنسيقه يعرضه `FollowReader` بدل الفقرات.
struct RichText {
    let key: String
    /// (الحجم) ← النصُّ، وموضعُ حرفٍ يُذهب إليه.
    let make: (CGFloat) -> (NSAttributedString, Int?)
}

enum SuraText {
    static func split(_ body: String) -> (basmala: String, ayat: String) {
        let parts = body.replacingOccurrences(of: "\r\n", with: "\n").components(separatedBy: "\n\n")
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty }
        guard parts.count > 1 else { return ("", parts.first ?? "") }
        return (parts[0], parts.dropFirst().joined(separator: " "))
    }

    /// النصُّ كما هو بلا تغيير — ورقمُ الآية ذهبيٌّ لا ينفصل عن آخرها، وآيةُ البحث مظلَّلة.
    static func rich(_ body: String, hafs: Bool, ayah: Int, palette p: Palette, id: String) -> RichText {
        RichText(key: "\(id)|\(hafs)|\(ayah)|\(body.utf8.count)") { size in
            let q = size * (hafs ? 1.55 : 1.3)
            let factor: CGFloat = hafs ? 1.9 : 2.35
            let name = hafs ? Mushaf.hafs : Mushaf.amiri
            let font = UIFont(name: name, size: q) ?? .systemFont(ofSize: q)
            let ink = UIColor(p.b800), gold = UIColor(p.gold600)
            func style(_ f: UIFont, _ s: CGFloat, _ align: NSTextAlignment, after: CGFloat) -> [NSAttributedString.Key: Any] {
                let line = max(f.lineHeight, (s * factor).rounded())
                let st = NSMutableParagraphStyle()
                st.baseWritingDirection = .rightToLeft
                st.alignment = align
                st.minimumLineHeight = line
                st.maximumLineHeight = line
                st.paragraphSpacing = after
                return [.font: f, .foregroundColor: ink, .paragraphStyle: st, .baselineOffset: (line - f.lineHeight) / 2]
            }
            let (basmala, raw) = split(body)
            let out = NSMutableAttributedString()
            if !basmala.isEmpty {
                let big = UIFont(name: name, size: q * 1.05) ?? font
                out.append(NSAttributedString(string: basmala + "\n", attributes: style(big, q * 1.05, .center, after: 12)))
            }
            let pattern = hafs ? "[٠-٩]+" : "\u{FD3F}[٠-٩]+\u{FD3E}"
            let ayat = raw.replacingOccurrences(of: " (" + pattern + ")", with: "\u{00A0}$1", options: .regularExpression)
            let text = NSMutableAttributedString(string: ayat, attributes: style(font, q, .right, after: 0))
            text.addAttribute(Spread.key, value: true, range: NSRange(location: 0, length: text.length))
            let ns = ayat as NSString
            var from = 0
            var mark: Int?
            let marks = (try? NSRegularExpression(pattern: pattern))?.matches(in: ayat, range: NSRange(location: 0, length: ns.length)) ?? []
            for m in marks {
                text.addAttribute(.foregroundColor, value: gold, range: m.range)
                if !hafs, let small = UIFont(name: name, size: q * 0.85) { text.addAttribute(.font, value: small, range: m.range) }
                if ayah > 0, number(ns.substring(with: m.range)) == ayah {
                    while from < m.range.location, let u = Unicode.Scalar(ns.character(at: from)), u.properties.isWhitespace { from += 1 }
                    text.addAttribute(.backgroundColor, value: UIColor(p.gold500.opacity(0.2)), range: NSRange(location: from, length: NSMaxRange(m.range) - from))
                    mark = out.length + from
                }
                from = NSMaxRange(m.range)
            }
            out.append(text)
            return (out, mark)
        }
    }

    private static func number(_ s: String) -> Int {
        s.unicodeScalars.reduce(0) { (0x0660...0x0669).contains($1.value) ? $0 * 10 + Int($1.value - 0x0660) : $0 }
    }
}

// MARK: - الشاشة

/// قارئُ السورة أصليّاً — كقارئ القرآن في `TextReader.kt`: رسمان، وتكبيرُ الخطّ، وموضعُه المحفوظ،
/// و«ختمتي» تتقدّم بالقراءة، والسابقةُ والتالية؛ وكلُّه بلا شبكة.
struct SuraPage: View {
    @EnvironmentObject private var shell: Shell
    @EnvironmentObject private var repo: Repo
    @Environment(\.palette) private var p
    let item: LibItem
    /// ما جاء من الخادم — وإلّا فما مع التطبيق.
    let body0: String
    let hafs0: String
    /// "quran" من الفهرس، و"khatma" من «ختمتي»، وإلّا فمن وردٍ أو رابط.
    let from: String
    let ayah: Int

    @State private var size = ReaderPref.size
    @State private var hafs = Keep.get("quran_script") == "hafs"
    @State private var ready = false
    @State private var closed = false
    @State private var start: Double = 0
    @State private var gate = Gate()

    private final class Gate { var open = false }

    private var reading: Bool { from == "khatma" }
    private var posKey: String { "read_pos_" + item.id + (from.isEmpty ? "_x" : "") }

    private func near(_ d: Int) -> LibItem? {
        repo.library?.items.first { $0.quranSura == item.quranSura + d }
    }

    var body: some View {
        VStack(spacing: 0) {
            tools
            if ready { reader } else {
                Text("جارٍ عرض السورة…").font(.app(size: 13)).foregroundColor(p.b600).frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .background(p.surface.ignoresSafeArea())
        .onAppear(perform: begin)
    }

    private func begin() {
        guard !ready else { return }
        if reading {
            if let k = Khatmas.shared.khatma, k.sura == item.quranSura { start = k.pos } else { Khatmas.shared.save(item.quranSura, 0) }
        } else {
            start = Keep.num(posKey)
            if from == "quran" { Keep.put("quran_last", item.id) }
        }
        if ayah > 0 { start = 0 }
        /* السورةُ الطويلةُ يأخذ رسمُها لحظة — فتُعرض الصفحةُ أوّلاً */
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) { ready = true }
    }

    private var reader: some View {
        let own = body0.isEmpty ? QuranBundle.body(item.quranSura) : body0
        let madina = hafs0.isEmpty ? QuranBundle.hafs(item.quranSura) : hafs0
        let on = hafs && !madina.isEmpty
        return GeometryReader { g in
            FollowReader(id: item.id, blocks: [], size: size, side: max(20, (g.size.width - 720) / 2), top: 18, bottom: 64,
                         header: AnyView(head(on, both: !madina.isEmpty).environment(\.palette, p).environment(\.layoutDirection, .rightToLeft)),
                         footer: AnyView(foot(on).environment(\.palette, p).environment(\.layoutDirection, .rightToLeft)),
                         start: start,
                         onScroll: { r, _ in moved(r) },
                         rich: SuraText.rich(on ? madina : own, hafs: on, ayah: ayah, palette: p, id: item.id))
        }
    }

    private func moved(_ r: Double) {
        if closed || Demo.on { return }
        /* أوّلُ رسمٍ يقع من الأعلى قبل الذهاب إلى الموضع المحفوظ — فلا يُمحى به */
        if r > 0 { gate.open = true } else if start > 0.005 && !gate.open { return }
        if reading {
            let sura = item.quranSura
            DispatchQueue.main.async { if !closed { Khatmas.shared.save(sura, r) } }
        } else { Keep.put(posKey, "\(r)") }
    }

    private var tools: some View {
        HStack(spacing: 6) {
            Button { shell.go("/library?quran=1") } label: {
                HStack(spacing: 4) {
                    Glyph(Li.back, 18, p.b600)
                    Text("الفهرس").font(.app(size: 12, weight: .bold)).foregroundColor(p.b600)
                }
                .padding(.horizontal, 4).frame(height: 38).tapArea(3)
            }
            .buttonStyle(Pressable())
            .accessibilityLabel("فهرس السور")
            Text(item.title).font(.app(size: 12, weight: .bold)).foregroundColor(p.b600).lineLimit(1).frame(maxWidth: .infinity)
            letter(-1, 12, "تصغير الخطّ")
            letter(1, 18, "تكبير الخطّ")
        }
        .padding(.horizontal, 16).frame(height: 54)
        .overlay(alignment: .bottom) { Hr(color: p.sand200.opacity(0.7)) }
    }

    private func letter(_ d: Int, _ s: CGFloat, _ label: String) -> some View {
        let next = ReaderPref.step(size, d)
        return Button { size = next; ReaderPref.size = next } label: {
            Text("أ").font(.app(size: s, weight: .bold)).foregroundColor(p.b700).frame(width: 40, height: 38)
                .background(RoundedRectangle(cornerRadius: 10).fill(p.b50))
        }
        .buttonStyle(Pressable())
        .disabled(next == size)
        .opacity(next == size ? 0.4 : 1)
        .accessibilityLabel(label)
    }

    private func head(_ on: Bool, both: Bool) -> some View {
        VStack(spacing: 12) {
            VStack(spacing: 2) {
                Text(item.title).font(.display(size: 18)).foregroundColor(p.b800)
                if !item.description.isEmpty { Text(item.description).font(.app(size: 11)).foregroundColor(p.b500) }
                if reading { Text("ختمتي").font(.app(size: 11, weight: .bold)).foregroundColor(p.gold600).padding(.top, 2) }
            }
            .multilineTextAlignment(.center)
            .frame(maxWidth: .infinity).padding(.horizontal, 16).padding(.vertical, 12)
            .flat(p.gold500.opacity(0.05), line: p.gold500.opacity(0.4))
            if both {
                HStack(spacing: 0) {
                    script("الخطّ الأميريّ", !on) { choose(false) }
                    script("مصحف المدينة", on) { choose(true) }
                }
                .padding(4).background(RoundedRectangle(cornerRadius: 12).fill(p.b50))
            }
        }
        .padding(.bottom, 20)
    }

    private func script(_ label: String, _ on: Bool, _ tap: @escaping () -> Void) -> some View {
        Button(action: tap) {
            Text(label).font(.app(size: 12, weight: .bold)).foregroundColor(on ? p.b800 : p.b500)
                .padding(.horizontal, 12).frame(height: 32)
                .background(RoundedRectangle(cornerRadius: 9).fill(on ? p.surface : .clear)).tapArea(4)
        }
        .buttonStyle(Pressable())
        .accessibilityLabel("رسم المصحف: \(label)")
        .accessibilityAddTraits(on ? .isSelected : [])
    }

    private func choose(_ h: Bool) {
        hafs = h
        Keep.put("quran_script", h ? "hafs" : "amiri")
    }

    private func foot(_ on: Bool) -> some View {
        VStack(spacing: 0) {
            if reading && item.quranSura == 114 {
                VStack(spacing: 12) {
                    Text("خاتمةُ المصحف").font(.display(size: 15)).foregroundColor(p.b800)
                    SolidButton(label: "أتممتُ الختمة — ابدأ ختمةً جديدة", size: 12, height: 40) { finish() }
                }
                .frame(maxWidth: .infinity).padding(16)
                .flat(p.gold500.opacity(0.05), line: p.gold500.opacity(0.4))
                .padding(.top, 32)
            }
            HStack(spacing: 8) {
                step("السابقة", near(-1))
                step("التالية", near(1))
            }
            .padding(.top, 32)
            Button { UIApplication.shared.open(URL(string: on ? "https://qurancomplex.gov.sa" : "https://tanzil.net")!) } label: {
                Text(on ? "نصُّ المصحف وخطُّه (حفص العثمانيّ) من مجمع الملك فهد لطباعة المصحف الشريف، برسم مصحف المدينة النبويّة، منقولان كما هما بلا تغيير."
                        : "نصُّ المصحف (الرسم العثمانيّ) من مشروع تنزيل — tanzil.net، منقولٌ كما هو بلا تغيير.")
                    .font(.app(size: 10.5)).foregroundColor(p.b400).underline().lineSpacing(4).multilineTextAlignment(.center)
            }
            .padding(.top, 26)
        }
    }

    @ViewBuilder
    private func step(_ label: String, _ to: LibItem?) -> some View {
        if let to {
            Button { shell.replace("/library/" + to.id) } label: {
                VStack(spacing: 2) {
                    Text(label).font(.app(size: 10)).foregroundColor(p.b400)
                    Text(to.title).font(.app(size: 12, weight: .bold)).foregroundColor(p.b700).lineLimit(1)
                }
                .frame(maxWidth: .infinity).padding(12).flat()
            }
            .buttonStyle(Pressable())
        } else { Color.clear.frame(maxWidth: .infinity, maxHeight: 1) }
    }

    private func finish() {
        guard !closed else { return }
        closed = true
        Task {
            if let why = await Khatmas.shared.finish() {
                closed = false
                Toast.show(why)
            } else {
                Toast.show("تقبّل الله منك — بدأتَ ختمةً جديدة")
                shell.go("/library?quran=1")
            }
        }
    }
}
