import SwiftUI
import CoreText
import UIKit

// MARK: - قارئُ النصّ: يُلوّن الكلمةَ التي تُتلى، ويجري مع التسجيل — كـ`Follow.kt` و`TextReader.fill` في أندرويد

/// من أين يعرف القارئُ موضعَ التلاوة.
struct FollowSource {
    /// (الموضع، المدّة) بالثواني
    let clock: () -> (Double, Double)
    let playing: () -> Bool
    let speed: () -> Double
}

/// ما تطلبه الصفحةُ من القارئ: موضعُه والقفزُ إليه.
final class ReaderControl {
    fileprivate weak var view: FollowTextView?
    var ratio: Double { view?.ratio ?? 0 }
    func go(_ r: Double) { view?.goTo(r) }
}

enum ReaderPref {
    static let sizes: [CGFloat] = [16, 18, 20, 23, 26, 30, 36]
    static var size: CGFloat {
        get { let v = CGFloat(Keep.num("reader_font")); return sizes.contains(v) ? v : 20 }
        set { Keep.put("reader_font", "\(Int(newValue))") }
    }
    /// تحريكُ النصّ مع التسجيل
    static var follow: Bool {
        get { Keep.get("audio_follow") != "0" }
        set { Keep.put("audio_follow", newValue ? "1" : "0") }
    }
    static func step(_ size: CGFloat, _ d: Int) -> CGFloat {
        let i = (sizes.firstIndex(of: size) ?? 2) + d
        return sizes[min(sizes.count - 1, max(0, i))]
    }
}

struct FollowReader: UIViewRepresentable {
    let id: String
    let blocks: [TextBlock]
    let size: CGFloat
    var side: CGFloat = 20
    var top: CGFloat = 8
    var bottom: CGFloat = 24
    var header: AnyView? = nil
    var footer: AnyView? = nil
    var marks: FollowMarks? = nil
    var source: FollowSource? = nil
    var following = false
    var bar = true
    var start: Double = 0
    var control: ReaderControl? = nil
    /// لُمست كلمة (رقمُها) — وتُجيب: أذهبت إليها؟
    var onWord: ((Int) -> Void)? = nil
    /// لمسةٌ على غير كلمة
    var onTap: (() -> Void)? = nil
    /// لمسةٌ في أثناء الضبط: موضعُ الحرف
    var onSync: ((Int) -> Void)? = nil
    /// (النسبة، الموضع)
    var onScroll: ((Double, CGFloat) -> Void)? = nil
    /// نصٌّ منسَّقٌ (السورة) بدل الفقرات
    var rich: RichText? = nil
    @Environment(\.palette) private var p

    func makeUIView(context: Context) -> FollowTextView { FollowTextView() }

    static func dismantleUIView(_ v: FollowTextView, coordinator: ()) { v.halt() }

    func updateUIView(_ v: FollowTextView, context: Context) {
        v.marks = marks
        v.source = source
        v.following = following
        v.onWord = onWord
        v.onTapElse = onTap
        v.onSync = onSync
        v.onScrolled = onScroll
        v.showsVerticalScrollIndicator = bar
        control?.view = v
        v.dress(id: id, blocks: blocks, size: size * Typeface.scale, palette: p, start: start,
                side: side, top: top, bottom: bottom, header: header, footer: footer, rich: rich)
    }
}

/// ملءُ السطر بتوسيع ما بين الكلمات وحده. ومحاذاةُ النظام تمدّ الحروفَ وتُزيح حركاتِ
/// الكلمة الأخيرة في السطر عن مواضعها — ولا يصحّ هذا في المصحف والأوراد.
enum Spread {
    static let key = NSAttributedString.Key("shathuly.spread")

    static func apply(_ s: NSAttributedString, width: CGFloat) -> NSAttributedString {
        guard s.length > 0 else { return s }
        let storage = NSTextStorage(attributedString: s)
        let lm = NSLayoutManager()
        lm.delegate = LineBreaks.shared
        let box = NSTextContainer(size: CGSize(width: width, height: .greatestFiniteMagnitude))
        box.lineFragmentPadding = 0
        lm.addTextContainer(box)
        storage.addLayoutManager(lm)
        lm.ensureLayout(for: box)
        let out = NSMutableAttributedString(attributedString: s)
        let ns = s.string as NSString
        out.beginEditing()
        lm.enumerateLineFragments(forGlyphRange: NSRange(location: 0, length: lm.numberOfGlyphs)) { _, _, _, glyphs, _ in
            let r = lm.characterRange(forGlyphRange: glyphs, actualGlyphRange: nil)
            guard r.length > 1, s.attribute(key, at: r.location, effectiveRange: nil) != nil else { return }
            var end = NSMaxRange(r)
            /* آخرُ سطرٍ في الفقرة يبقى على حاله */
            if end >= ns.length || breaks(ns.character(at: end - 1)) { return }
            while end > r.location, space(ns.character(at: end - 1)) { end -= 1 }
            var gaps: [Int] = []
            for i in r.location..<max(r.location, end - 1) where space(ns.character(at: i)) && !mark(ns.character(at: i + 1)) { gaps.append(i) }
            if gaps.isEmpty { return }
            /* طولُ السطر من محرّك الخطوط نفسِه — فقياسُ المستطيل يعود بعرض الصفحة كلِّه */
            let line = CTLineCreateWithAttributedString(s.attributedSubstring(from: NSRange(location: r.location, length: end - r.location)))
            let slack = width - CGFloat(CTLineGetTypographicBounds(line, nil, nil, nil)) - 1.5
            guard slack > 0.5 else { return }
            let add = slack / CGFloat(gaps.count)
            for i in gaps { out.addAttribute(.kern, value: add, range: NSRange(location: i, length: 1)) }
        }
        out.endEditing()
        return out
    }

    private static func space(_ c: unichar) -> Bool { c == 0x20 || c == 0xA0 }
    private static func breaks(_ c: unichar) -> Bool { c == 0x0A || c == 0x2028 || c == 0x2029 }
    /// علامةٌ (كعلامات الوقف) تقوم على المسافة التي قبلها — فلا يُفصل بينهما.
    static func mark(_ c: unichar) -> Bool {
        (0x610...0x61A).contains(c) || (0x64B...0x65F).contains(c) || c == 0x670 || (0x6D6...0x6ED).contains(c) || (0x8D3...0x8FF).contains(c)
    }
}

/// علامةُ الوقف تتبع الكلمةَ التي قبلها: فلا يُكسر السطرُ بينهما فتنزل وحدها إلى أوّل
/// السطر التالي. والنصُّ نفسُه لا يُمسّ.
final class LineBreaks: NSObject, NSLayoutManagerDelegate {
    static let shared = LineBreaks()

    func layoutManager(_ lm: NSLayoutManager, shouldBreakLineByWordBeforeCharacterAt i: Int) -> Bool {
        guard let s = lm.textStorage?.string as NSString?, i < s.length else { return true }
        return !Spread.mark(s.character(at: i))
    }
}

final class FollowTextView: UITextView, UITextViewDelegate, UIGestureRecognizerDelegate {
    var marks: FollowMarks?
    var source: FollowSource?
    var following = false
    var onWord: ((Int) -> Void)?
    var onTapElse: (() -> Void)?
    var onSync: ((Int) -> Void)?
    var onScrolled: ((Double, CGFloat) -> Void)?

    private static let lead: CGFloat = 0.35
    private static let tau = 0.3
    private static let look = 2.5
    private static let near: CGFloat = 8
    private static let drag: CGFloat = 32

    private var key = ""
    private var blocks: [TextBlock] = []
    /// بدايةُ كلّ فقرةٍ في النصّ كلِّه (بوحدات UTF-16)
    private var at: [Int] = []
    private var lineH: [CGFloat] = []
    private var tops: [CGFloat] = []
    private var laidW: CGFloat = 0
    /// النصُّ قبل توسيع مسافاته، والعرضُ الذي وُسّع له
    private var raw: NSAttributedString?
    private var rawW: CGFloat = 0
    private var ink = UIColor.black
    private var headInk = UIColor.black
    private var litInk = UIColor.black
    private var litBg = UIColor.clear
    private var liveBg = UIColor.clear

    private let ground = UIView()
    private let live = UIView()
    private let tapBg = UIView()
    private var litWord = -1
    private var liveBlock = -1

    private var headHost: UIHostingController<AnyView>?
    private var footHost: UIHostingController<AnyView>?
    private var headH: CGFloat = 0
    private var footH: CGFloat = 0
    private var side: CGFloat = 20
    private var padTop: CGFloat = 0
    private var padBottom: CGFloat = 0
    private var wantRatio: Double?
    private var wantChar: Int?

    private var link: CADisplayLink?
    private var steering = false
    private var holdUntil: Double = 0
    private var moved: CGFloat = 0
    private var lastY: CGFloat = 0
    private var handT: Double = 0
    private var shownT: Double = -1
    private var lastFrame: Double = 0
    private var pos: CGFloat = -1
    private var still = true

    init() {
        /* TextKit 1: مواضعُ الكلمات منه تُقرأ مباشرةً */
        let storage = NSTextStorage()
        let lm = NSLayoutManager()
        lm.delegate = LineBreaks.shared
        lm.allowsNonContiguousLayout = false
        storage.addLayoutManager(lm)
        let box = NSTextContainer(size: CGSize(width: 0, height: CGFloat.greatestFiniteMagnitude))
        box.widthTracksTextView = true
        box.lineFragmentPadding = 0
        lm.addTextContainer(box)
        super.init(frame: .zero, textContainer: box)
        isEditable = false
        isSelectable = true
        backgroundColor = .clear
        semanticContentAttribute = .forceRightToLeft
        contentInsetAdjustmentBehavior = .never
        alwaysBounceVertical = true
        delegate = self
        for v in [live, tapBg, ground] {
            v.isUserInteractionEnabled = false
            v.layer.cornerRadius = 8
            v.isHidden = true
            insertSubview(v, at: 0)
        }
        let tap = UITapGestureRecognizer(target: self, action: #selector(tapped(_:)))
        tap.delegate = self
        tap.cancelsTouchesInView = false
        addGestureRecognizer(tap)
    }

    required init?(coder: NSCoder) { nil }

    // MARK: البناء

    func dress(id: String, blocks: [TextBlock], size: CGFloat, palette: Palette, start: Double, side: CGFloat,
               top: CGFloat, bottom: CGFloat, header: AnyView?, footer: AnyView?, rich: RichText? = nil) {
        self.side = side
        padTop = top
        padBottom = bottom
        headHost = host(header, headHost)
        footHost = host(footer, footHost)
        let k = rich.map { "\($0.key)|\(size)|\(palette.dark)" } ?? "\(id)|\(blocks.count)|\(blocks.reduce(0) { $0 &* 31 &+ $1.text.hashValue })|\(size)|\(palette.dark)"
        if k != key {
            let first = key.isEmpty
            let keep = first ? start : ratio
            key = k
            self.blocks = blocks
            ink = UIColor(palette.readInk)
            headInk = UIColor(palette.b700)
            litInk = UIColor(Color(hex: palette.dark ? 0xA0F0CD : 0x045C42))
            litBg = UIColor(Color(hex: palette.dark ? 0x1E4E3C : 0xBEE6D3))
            liveBg = UIColor(palette.mint)
            litWord = -1
            liveBlock = -1
            ground.isHidden = true
            live.isHidden = true
            if let rich {
                let (text, spot) = rich.make(size)
                at = [0]
                lineH = [0]
                raw = text
                wantChar = first ? spot : nil
            } else { compose(size) }
            laidW = 0
            rawW = 0
            wantRatio = keep > 0.005 ? keep : nil
        }
        remeasure()
        setNeedsLayout()
    }

    private func host(_ v: AnyView?, _ old: UIHostingController<AnyView>?) -> UIHostingController<AnyView>? {
        guard let v else {
            old?.view.removeFromSuperview()
            return nil
        }
        if let old { old.rootView = v; return old }
        let c = UIHostingController(rootView: v)
        c.view.backgroundColor = .clear
        if #available(iOS 16.4, *) { c.safeAreaRegions = [] }
        addSubview(c.view)
        return c
    }

    private func compose(_ size: CGFloat) {
        let out = NSMutableAttributedString()
        at = []
        lineH = []
        let hafs = UIFont(name: Mushaf.hafs, size: size * 1.12) ?? .systemFont(ofSize: size)
        let other = UIFont(name: Mushaf.amiri, size: size) ?? .systemFont(ofSize: size)
        let kufi = UIFont(name: Typeface.display(.bold), size: size * 1.12) ?? .boldSystemFont(ofSize: size)
        let line = (size * 2.05).rounded()
        let width = (bounds.width > 0 ? bounds.width : UIScreen.main.bounds.width) - 2 * side
        let wide = width / (size * 0.52) >= 30
        for (i, b) in blocks.enumerated() {
            at.append(out.length)
            /* السطرُ الجديدُ داخل الفقرة «فاصلُ سطر» لا فقرةٌ جديدة — وطولُه واحد فلا تتغيّر المواضع */
            let text = b.text.replacingOccurrences(of: "\n", with: "\u{2028}") + (i < blocks.count - 1 ? "\n" : "")
            let st = NSMutableParagraphStyle()
            st.baseWritingDirection = .rightToLeft
            if b.heading {
                let h = (kufi.lineHeight * 1.1).rounded()
                st.minimumLineHeight = h
                st.maximumLineHeight = h
                st.alignment = .right
                st.paragraphSpacingBefore = i == 0 ? 0 : 16
                st.paragraphSpacing = 8
                lineH.append(h)
                out.append(NSAttributedString(string: text, attributes: [
                    .font: kufi, .foregroundColor: headInk, .paragraphStyle: st,
                    .baselineOffset: (h - kufi.lineHeight) / 2,
                ]))
            } else {
                st.minimumLineHeight = line
                st.maximumLineHeight = line
                st.alignment = .right
                st.paragraphSpacing = 16
                lineH.append(line)
                let part = NSMutableAttributedString(string: text, attributes: [
                    .font: hafs, .foregroundColor: ink, .paragraphStyle: st,
                    .baselineOffset: (line - hafs.lineHeight) / 2,
                ])
                var n = 0
                var from = -1
                func close() {
                    if from >= 0 { part.addAttribute(.font, value: other, range: NSRange(location: from, length: n - from)) }
                    from = -1
                }
                for u in text.unicodeScalars {
                    let keep = Mushaf.letter(u.value) || u.value == 0x2028 || u.value == 10
                    if keep { close() } else if from < 0 { from = n }
                    n += u.utf16.count
                }
                close()
                if wide { part.addAttribute(Spread.key, value: true, range: NSRange(location: 0, length: part.length)) }
                out.append(part)
            }
        }
        raw = out
    }

    /// يُوضع النصُّ بعد أن يُعرف عرضُه: فالسطورُ تُملأ بتوسيع ما بين الكلمات.
    private func fill() {
        let w = (bounds.width - textContainerInset.left - textContainerInset.right).rounded(.down)
        guard let raw, w > 0, w != rawW else { return }
        if rawW > 0 && wantRatio == nil { wantRatio = ratio }
        rawW = w
        steering = true
        attributedText = Spread.apply(raw, width: w)
        steering = false
        laidW = 0
    }

    private func remeasure() {
        let w = bounds.width
        guard w > 0 else { return }
        func h(_ c: UIHostingController<AnyView>?) -> CGFloat {
            guard let c else { return 0 }
            return c.sizeThatFits(in: CGSize(width: w - 2 * side, height: .greatestFiniteMagnitude)).height.rounded(.up)
        }
        let a = h(headHost), b = h(footHost)
        let want = UIEdgeInsets(top: padTop + a, left: side, bottom: padBottom + b, right: side)
        if want != textContainerInset { textContainerInset = want; laidW = 0 }
        headH = a
        footH = b
    }

    override func layoutSubviews() {
        if bounds.width > 0 && laidW != bounds.width { remeasure() }
        fill()
        super.layoutSubviews()
        guard bounds.width > 0 else { return }
        if laidW != bounds.width {
            laidW = bounds.width
            layoutManager.ensureLayout(for: textContainer)
            tops = at.map { a in
                guard textStorage.length > 0 else { return 0 }
                let g = layoutManager.glyphIndexForCharacter(at: min(a, textStorage.length - 1))
                return layoutManager.lineFragmentRect(forGlyphAt: g, effectiveRange: nil).minY + textContainerInset.top
            }
            litWord = -1
            liveBlock = -1
            pos = -1
        }
        headHost?.view.frame = CGRect(x: side, y: padTop, width: bounds.width - 2 * side, height: headH)
        let end = textContainerInset.top + layoutManager.usedRect(for: textContainer).height
        footHost?.view.frame = CGRect(x: side, y: end, width: bounds.width - 2 * side, height: footH)
        if let r = wantRatio, contentSize.height > 0, bounds.height > 0 {
            wantRatio = nil
            DispatchQueue.main.async { [weak self] in self?.goTo(r) }
        }
        if let c = wantChar, contentSize.height > 0, bounds.height > 0 {
            wantChar = nil
            DispatchQueue.main.async { [weak self] in
                guard let self, self.span > 0, c < self.textStorage.length else { return }
                let y = self.layoutManager.lineFragmentRect(forGlyphAt: self.layoutManager.glyphIndexForCharacter(at: c), effectiveRange: nil).minY
                self.goTo(Double((y + self.textContainerInset.top - self.bounds.height / 4) / self.span))
            }
        }
        if window != nil && link == nil { begin() }
    }

    // MARK: الموضع

    private var span: CGFloat { max(0, contentSize.height - bounds.height) }
    var ratio: Double { span > 0 ? Double(min(1, max(0, contentOffset.y / span))) : 0 }

    func goTo(_ r: Double) {
        steering = true
        setContentOffset(CGPoint(x: 0, y: span * CGFloat(min(1, max(0, r)))), animated: false)
        steering = false
        pos = -1
        lastY = contentOffset.y
        onScrolled?(ratio, contentOffset.y)
    }

    func scrollViewWillBeginDragging(_ s: UIScrollView) {
        if CACurrentMediaTime() >= holdUntil { moved = 0 }
        lastY = contentOffset.y
    }

    func scrollViewDidScroll(_ s: UIScrollView) {
        let y = contentOffset.y
        let d = abs(y - lastY)
        lastY = y
        if steering { return }
        if isTracking || isDragging || isDecelerating {
            moved += d
            if moved >= Self.drag {
                holdUntil = CACurrentMediaTime() + Self.look
                handT = source?.clock().0 ?? 0
            }
        }
        onScrolled?(ratio, y)
    }

    // MARK: الجريان

    override func didMoveToWindow() {
        super.didMoveToWindow()
        if window == nil { halt() } else { begin() }
    }

    private final class Relay {
        weak var view: FollowTextView?
        init(_ v: FollowTextView) { view = v }
        @objc func frame(_ l: CADisplayLink) { if let view { view.step(l) } else { l.invalidate() } }
    }

    private func begin() {
        guard link == nil, source != nil else { return }
        let l = CADisplayLink(target: Relay(self), selector: #selector(Relay.frame(_:)))
        l.preferredFramesPerSecond = 10
        l.add(to: .main, forMode: .common)
        link = l
    }

    func halt() {
        link?.invalidate()
        link = nil
    }

    private func step(_ l: CADisplayLink) {
        guard let source, let marks, laidW > 0 else { return }
        let (now, total) = source.clock()
        let playing = source.playing()
        let fps = playing ? 60 : 10
        if l.preferredFramesPerSecond != fps { l.preferredFramesPerSecond = fps }
        paintWord(marks.liveWords, now)
        paintLive(marks, now, total)
        guard playing, following || marks.syncing, total > 0 else { shownT = -1; lastFrame = 0; return }
        let t0 = CACurrentMediaTime()
        let dt = lastFrame == 0 ? 0 : min(0.1, max(0, t0 - lastFrame))
        lastFrame = t0
        if span <= 2 { return }
        if isTracking || isDragging || isDecelerating || t0 < holdUntil || selectedRange.length > 0 {
            pos = -1
            return
        }
        if shownT < 0 { shownT = now } else {
            let ahead = shownT + dt * source.speed()
            let err = now - ahead
            shownT = abs(err) > 0.75 ? now : ahead + err * 0.1
        }
        let v = bounds.height
        let y = contentOffset.y
        if moved >= Self.drag {
            moved = 0
            if y > 2 && y < span - 2 { marks.correct(handT, char(atY: y + Self.lead * v)) }
        }
        let spot: CGFloat?
        if let w = marks.liveWords { spot = yOfWord(w, shownT) } else { spot = yOfChar(marks.char(at: shownT, total: total), marks) }
        guard let spot else { return }
        let target = min(span, max(0, spot - Self.lead * v))
        var p = pos < 0 ? y : pos
        let d = target - p
        p = abs(d) > v * 1.5 ? target : p + d * CGFloat(1 - exp(-dt / Self.tau))
        pos = p
        let scale = window?.screen.scale ?? 2
        let ny = (p * scale).rounded() / scale
        if ny != y {
            steering = true
            contentOffset = CGPoint(x: 0, y: ny)
            steering = false
            lastY = ny
            onScrolled?(ratio, ny)
        }
    }

    // MARK: التلوين

    private func range(_ loc: WordTimes.Loc) -> NSRange? {
        guard at.indices.contains(loc.block) else { return nil }
        let r = NSRange(location: at[loc.block] + loc.start, length: loc.end - loc.start)
        return NSMaxRange(r) <= textStorage.length ? r : nil
    }

    /// مستطيلُ الكلمة في إحداثيّات القارئ — ارتفاعُه ارتفاعُ سطرها.
    private func rect(_ loc: WordTimes.Loc) -> CGRect? {
        guard let r = range(loc) else { return nil }
        let g = layoutManager.glyphRange(forCharacterRange: r, actualCharacterRange: nil)
        guard g.length > 0 else { return nil }
        var box = CGRect.null
        layoutManager.enumerateEnclosingRects(forGlyphRange: g, withinSelectedGlyphRange: NSRange(location: NSNotFound, length: 0), in: textContainer) { q, stop in
            box = q
            stop.pointee = true
        }
        if box.isNull { return nil }
        let used = layoutManager.lineFragmentUsedRect(forGlyphAt: g.location, effectiveRange: nil)
        let h = lineH[loc.block]
        return CGRect(x: box.minX + textContainerInset.left, y: used.maxY - h + textContainerInset.top, width: box.width, height: h)
    }

    private func paintWord(_ words: WordTimes?, _ t: Double) {
        let w = words?.word(at: t) ?? -1
        if w == litWord { return }
        textStorage.beginEditing()
        if litWord >= 0, let old = marks?.words?.at, old.indices.contains(litWord), let r = range(old[litWord]) {
            textStorage.addAttribute(.foregroundColor, value: blocks[old[litWord].block].heading ? headInk : ink, range: r)
        }
        if w >= 0, let words, let r = range(words.at[w]) {
            textStorage.addAttribute(.foregroundColor, value: litInk, range: r)
        }
        textStorage.endEditing()
        litWord = w
        if w >= 0, let words, let r = rect(words.at[w]) {
            ground.frame = r.insetBy(dx: -2, dy: 1)
            ground.backgroundColor = litBg
            ground.isHidden = false
            sendSubviewToBack(ground)
        } else {
            ground.isHidden = true
        }
    }

    private func frame(ofBlock b: Int) -> CGRect? {
        guard at.indices.contains(b) else { return nil }
        let n = (blocks[b].text as NSString).length
        let g = layoutManager.glyphRange(forCharacterRange: NSRange(location: at[b], length: n), actualCharacterRange: nil)
        let r = layoutManager.boundingRect(forGlyphRange: g, in: textContainer)
        return CGRect(x: textContainerInset.left - 6, y: r.minY + textContainerInset.top - 4,
                      width: bounds.width - textContainerInset.left - textContainerInset.right + 12, height: r.height + 8)
    }

    private func paintLive(_ m: FollowMarks, _ now: Double, _ total: Double) {
        let b = (m.syncing || (!m.shared.isEmpty && !m.worded)) && total > 0 ? m.block(of: m.char(at: now, total: total)) : -1
        if b == liveBlock { return }
        liveBlock = b
        if b >= 0, let f = frame(ofBlock: b) {
            live.frame = f
            live.backgroundColor = liveBg
            live.isHidden = false
            sendSubviewToBack(live)
        } else {
            live.isHidden = true
        }
    }

    // MARK: من الموضع إلى الكلام وعكسُه

    private func yOfChar(_ c: Double, _ m: FollowMarks) -> CGFloat? {
        let i = m.block(of: c)
        guard tops.indices.contains(i) else { return nil }
        let end = tops.indices.contains(i + 1) ? tops[i + 1] : textContainerInset.top + layoutManager.usedRect(for: textContainer).height
        let f = min(1, max(0, (c - Double(m.starts[i])) / Double(max(1, m.lens[i]))))
        return tops[i] + CGFloat(f) * (end - tops[i])
    }

    private func char(atY y: CGFloat) -> Int {
        guard let m = marks else { return 0 }
        var last = 0
        for i in tops.indices {
            let top = tops[i]
            let end = tops.indices.contains(i + 1) ? tops[i + 1] : textContainerInset.top + layoutManager.usedRect(for: textContainer).height
            if y < top { return m.starts[i] }
            if y < end { return m.starts[i] + Int((Double((y - top) / max(end - top, 1)) * Double(m.lens[i])).rounded()) }
            last = m.starts[i] + m.lens[i]
        }
        return last
    }

    private func yOfWord(_ words: WordTimes, _ t: Double) -> CGFloat? {
        let row = max(0, words.row(at: t))
        guard let r = rect(words.at[words.wordOf(row)]) else { return nil }
        let x = r.maxX - CGFloat(words.part(row, t)) * r.width
        let left = textContainerInset.left, w = max(1, bounds.width - left - textContainerInset.right)
        let passed = min(1, max(0, (left + w - x) / w))
        return r.minY + passed * r.height
    }

    /// (الفقرة، موضعُ الحرف فيها) تحت الإصبع.
    private func spot(_ p: CGPoint) -> (Int, Int)? {
        let q = CGPoint(x: p.x - textContainerInset.left, y: p.y - textContainerInset.top)
        guard q.y >= 0, q.y < layoutManager.usedRect(for: textContainer).height, textStorage.length > 0 else { return nil }
        let g = layoutManager.glyphIndex(for: q, in: textContainer)
        let c = layoutManager.characterIndexForGlyph(at: g)
        guard let b = at.lastIndex(where: { $0 <= c }) else { return nil }
        return (b, min(c - at[b], (blocks[b].text as NSString).length))
    }

    private func word(_ words: WordTimes, _ p: CGPoint) -> Int {
        guard let (b, c) = spot(p) else { return -1 }
        var best = -1
        var far = Self.near
        for (n, loc) in words.at.enumerated() where loc.block == b && loc.start <= c + 40 && loc.end >= c - 40 {
            guard let r = rect(loc), p.y >= r.minY - 1, p.y <= r.maxY + 1 else { continue }
            let d = p.x < r.minX ? r.minX - p.x : p.x > r.maxX ? p.x - r.maxX : 0
            if d == 0 { return n }
            if d < far { far = d; best = n }
        }
        return best
    }

    // MARK: اللمس

    func gestureRecognizer(_ g: UIGestureRecognizer, shouldReceive touch: UITouch) -> Bool {
        still = !isDecelerating
        for h in [headHost?.view, footHost?.view] { if let h, touch.view?.isDescendant(of: h) == true { return false } }
        return true
    }

    func gestureRecognizer(_ g: UIGestureRecognizer, shouldRecognizeSimultaneouslyWith other: UIGestureRecognizer) -> Bool { true }

    @objc private func tapped(_ g: UITapGestureRecognizer) {
        guard still else { return }
        if selectedRange.length > 0 { return }
        let p = g.location(in: self)
        if let m = marks, m.syncing {
            guard let (b, c) = spot(p) else { return }
            let t = Array(blocks[b].text.utf16)
            var off = min(c, t.count)
            while off > 0, let u = Unicode.Scalar(t[off - 1]), !u.properties.isWhitespace { off -= 1 }
            onSync?(m.starts[b] + off)
            flash(b)
            return
        }
        if let words = marks?.liveWords, let onWord {
            let w = word(words, p)
            if w >= 0 { onWord(w); return }
        }
        onTapElse?()
    }

    private func flash(_ b: Int) {
        guard let f = frame(ofBlock: b) else { return }
        tapBg.frame = f
        tapBg.backgroundColor = UIColor(Color(hex: 0xB7935A, alpha: 0.2))
        tapBg.isHidden = false
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.7) { [weak self] in self?.tapBg.isHidden = true }
    }
}
