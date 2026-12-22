import SwiftUI

extension Color {
    init(hex: UInt32, alpha: Double = 1) {
        self.init(
            .sRGB,
            red: Double((hex >> 16) & 0xFF) / 255,
            green: Double((hex >> 8) & 0xFF) / 255,
            blue: Double(hex & 0xFF) / 255,
            opacity: alpha
        )
    }
}

/// خطّا الموقع: «تجوّل» (Tajawal) للنصوص، و«نوتو كوفي» (Noto Kufi Arabic) للعناوين —
/// والملفّاتُ في `Fonts/` (من تطبيق أندرويد، برخصة OFL معها)، مسجّلةٌ في `UIAppFonts`.
/// وبقياسٍ ثابتٍ كـ`.system(size:)` — فلا تكبر الصفحاتُ مع خطّ الجهاز فيختلّ تخطيطها.
enum Typeface {
    /// «حجم الخط» من «حسابي» (`font_scale`: ٩٠–١٣٠) — يكبر به كلُّ نصٍّ في التطبيق كما يكبر الموقع.
    static var userScale: CGFloat = 1
    /// حجمُ النصّ في إعدادات الآيفون (Dynamic Type) — فمن كبّر خطَّ جهازه كبر له التطبيق أيضاً.
    static var systemScale: CGFloat = 1
    /// كلاهما معاً (فيصغر «صغير» ويكبر «كبير» على أيّ حجمٍ للجهاز)، وأقصاه ١٣٠٪ كأكبر
    /// «حجم الخط» في الموقع — فلا ينكسر التخطيط.
    static var scale: CGFloat { min(1.3, max(0.85, userScale * systemScale)) }

    static func factor(_ size: DynamicTypeSize) -> CGFloat {
        switch size {
        case .xSmall: return 0.9
        case .small: return 0.94
        case .medium: return 0.97
        case .large: return 1
        case .xLarge: return 1.1
        case .xxLarge: return 1.2
        default: return 1.3
        }
    }

    static func body(_ w: Font.Weight) -> String {
        switch w {
        case .medium: return "Tajawal-Medium"
        /* الموقع يطلب ٦٠٠ و«تجوّل» بلا ٦٠٠ — فيأخذ المتصفّحُ العريض (٧٠٠)، وكذا هنا */
        case .semibold, .bold, .heavy, .black: return "Tajawal-Bold"
        default: return "Tajawal-Regular"
        }
    }

    static func display(_ w: Font.Weight) -> String {
        switch w {
        case .medium, .semibold: return "NotoKufiArabic-SemiBold"
        case .bold, .heavy, .black: return "NotoKufiArabic-Bold"
        default: return "NotoKufiArabic-Regular"
        }
    }
}

/// خطُّ المصحف لنصوص القراءة كقارئ الموقع («Wird Mushaf»): حروفُ العربيّة وحركاتُها بخطّ مجمع
/// الملك فهد (حفص، كما وزّعه المجمعُ بلا تغيير — ورخصتُه في `Fonts/`)، وما سواها بخطّ الموقع:
/// فذلك الخطُّ يرسم الأرقامَ علاماتِ آياتٍ والفواصلَ زخارف. ويُكبَّر ١١٢٪ كـ`size-adjust` في الموقع.
enum Mushaf {
    static let hafs = "kfgqpchafsuthmanicscript-Reg"
    static let amiri = "AmiriQuran-Regular"

    /// مجالُ حروف «Wird Mushaf» (`unicode-range` في الموقع).
    static func letter(_ v: UInt32) -> Bool {
        v == 0x20 || v == 0xA0 || (0x621...0x63A).contains(v) || (0x640...0x65F).contains(v)
            || (0x670...0x6D3).contains(v) || (0x6D6...0x6DC).contains(v) || (0x6DE...0x6E8).contains(v)
            || (0x6EA...0x6ED).contains(v) || (0x200C...0x200D).contains(v)
    }

    static func text(_ s: String, size: CGFloat) -> AttributedString {
        var out = AttributedString()
        var run = ""
        var mushaf = true
        func flush() {
            guard !run.isEmpty else { return }
            var a = AttributedString(run)
            let f: Font = mushaf ? Font.custom(hafs, fixedSize: size * 1.12 * Typeface.scale) : Font.app(size: size)
            a.font = f
            out.append(a)
            run = ""
        }
        for ch in s {
            let m = ch.unicodeScalars.allSatisfy { letter($0.value) }
            if m != mushaf {
                flush()
                mushaf = m
            }
            run.append(ch)
        }
        flush()
        return out
    }
}

/// فقراتُ نصٍّ بخطّ المصحف محفوظةً لكلّ نصٍّ ومقاس: صفحةُ المادّة تُعاد مرّتين في الثانية ما دام
/// تسجيلٌ يعمل (موضعُ التشغيل)، فلو بُني النصُّ في كلّ مرّةٍ لأثقل الجهازَ في الكتب الطويلة.
final class MushafCache {
    private var key = ""
    private var value: [AttributedString] = []

    func paragraphs(_ text: String, id: String, size: CGFloat, quran: Bool) -> [AttributedString] {
        let k = "\(id)|\(text.utf8.count)|\(size)|\(quran)"
        if k == key { return value }
        value = text.components(separatedBy: "\n\n")
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
            .map { para in
                if quran {
                    var a = AttributedString(para)
                    let f: Font = Font.custom(Mushaf.amiri, fixedSize: size * Typeface.scale)
                    a.font = f
                    return a
                }
                return Mushaf.text(para, size: size)
            }
        key = k
        return value
    }
}

extension Font {
    /// نصُّ الموقع (Tajawal).
    static func app(size: CGFloat, weight: Font.Weight = .regular) -> Font {
        .custom(Typeface.body(weight), fixedSize: size * Typeface.scale)
    }

    /// عنوانٌ كـ`font-display` في الموقع (Noto Kufi Arabic).
    static func display(size: CGFloat, weight: Font.Weight = .bold) -> Font {
        .custom(Typeface.display(weight), fixedSize: size * Typeface.scale)
    }
}

/// ألوانُ الموقع — منقولةٌ من `Theme.kt` في أندرويد، وهي من ألوان الموقع نفسِه.
/// فمن غيّر لوناً في الموقع غيّره هنا وهناك.
struct Palette {
    let dark: Bool

    private func c(_ light: UInt32, _ night: UInt32) -> Color {
        Color(hex: dark ? night : light)
    }

    var bg: Color { c(0xF7F8F7, 0x121815) }
    var surface: Color { c(0xFFFFFF, 0x1A221E) }
    var b50: Color { c(0xF2F7F4, 0x202A25) }
    var b100: Color { c(0xDCEBE2, 0x2F3D35) }
    var b200: Color { c(0xBCD8C8, 0x405247) }
    /* حبرُ الكتابة أغمقُ منذ ٢٫١٤٠ — كـ`Theme.kt` و`globals.css` */
    var b300: Color { c(0x64756C, 0x88A694) }
    var b400: Color { c(0x4F6258, 0xA5C3B2) }
    var b500: Color { c(0x465A50, 0x98CDB1) }
    var b600: Color { c(0x3D5147, 0x7CC49E) }
    var b700: Color { c(0x184A39, 0xBEDECC) }
    var b800: Color { c(0x10392D, 0xE8F3EC) }
    var b900: Color { c(0x13271E, 0xF4FAF6) }
    var sand50: Color { c(0xFAF7F1, 0x1C231F) }
    var sand100: Color { c(0xF2ECE0, 0x28302B) }
    var sand200: Color { c(0xE6D9C2, 0x38423B) }
    var sand300: Color { c(0xD4BF9B, 0x968870) }
    var gold500: Color { c(0xB7935A, 0xD6B780) }
    var gold600: Color { c(0x805D22, 0xE8CEA0) }
    /// ألوانُ التعبئة (الأيقونات والشرائط) — تبقى زاهيةً وإن غمُق حبرُ الكتابة.
    var fill300: Color { c(0x8FBDA4, 0x88A694) }
    var fill600: Color { c(0x2D664C, 0x7CC49E) }
    var fillGold: Color { c(0x9C7C46, 0xE8CEA0) }
    var mint: Color { c(0xE3F3EB, 0x1E342B) }
    var azure: Color { c(0xE8F2F7, 0x1B2A32) }
    var ivory: Color { c(0xFAF9F5, 0x202521) }
    var jade: Color { c(0x16876B, 0x40B28E) }
    var sky: Color { c(0x0369A1, 0x7DD3FC) }
    var sky800: Color { c(0x075985, 0x7DD3FC) }
    var red: Color { c(0xDC2626, 0xFCA5A5) }
    /// الشريطان: الأعلى والسفليّ.
    var bar: Color { c(0xFAF9F4, 0x1A221E) }
    var barInk: Color { c(0x385448, 0xA5C3B2) }
    var barOn: Color { c(0x154D39, 0xE8F3EC) }
    var barPill: Color { c(0xDCEDE3, 0x2F3D35) }
    var barLine: Color { c(0xE5E8DF, 0x2F3D35) }
    /// أخضرُ الأبواب العميق (القرآن والسلسلة) — واحدٌ في الوضعين.
    var deep: Color { Color(hex: 0x25523E) }
    /// حدُّ البطاقات المسطّحة.
    var panelLine: Color { sand200.opacity(0.8) }
    /// حبرُ نصّ القراءة.
    var readInk: Color { c(0x152D23, 0xE8F3EC) }
    var primary: Color { c(0x2D664C, 0x2F7B59) }
    var onPrimary: Color { .white }
    var errBg: Color { c(0xFEF2F2, 0x3A2020) }
    var errFg: Color { c(0xB91C1C, 0xFCA5A5) }
    var shadow: Color { dark ? .clear : Color(hex: 0x1F4233, alpha: 0.08) }
    /// لونُ ظلّ البطاقات (`--shadow` في الموقع).
    var shadowTone: Color { Color(hex: 0x1F4233) }
}

private struct PaletteKey: EnvironmentKey {
    static let defaultValue = Palette(dark: false)
}

extension EnvironmentValues {
    var palette: Palette {
        get { self[PaletteKey.self] }
        set { self[PaletteKey.self] = newValue }
    }
}

/// خلفيّةُ الصفحات كلّها كالرئيسيّة: نعناعيٌّ خفيفٌ في الأعلى يذوب في العاجيّ — كـ`PageBg.kt`.
struct PageBg: View {
    @Environment(\.palette) private var p

    var body: some View {
        ZStack {
            p.ivory
            LinearGradient(stops: [
                .init(color: p.mint.opacity(0.6), location: 0),
                .init(color: p.mint.opacity(0), location: 0.5),
                .init(color: p.sand50.opacity(0), location: 0.5),
                .init(color: p.sand50, location: 1),
            ], startPoint: .top, endPoint: .bottom)
        }
        .ignoresSafeArea()
    }
}

// MARK: - قطعٌ مشتركة

/// البطاقةُ البيضاءُ بزواياها وظلّها الخفيف — كبطاقات الموقع.
struct CardSkin: ViewModifier {
    @Environment(\.palette) private var p
    var edge: Color? = nil

    /// كـ`.card` في الموقع: زوايا ١٦، وحافّةٌ خضراءُ خفيفة، وظلٌّ ليّنٌ مزدوج (`shadow-soft`).
    /// ويُقصّ المحتوى قبل الخلفيّة — فقد كان القصُّ بعدها يمحو الظلّ.
    func body(content: Content) -> some View {
        content
            .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
            .background(
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .fill(p.surface)
                    .shadow(color: p.shadowTone.opacity(p.dark ? 0 : 0.09), radius: 1.5, x: 0, y: 1)
                    .shadow(color: p.shadowTone.opacity(p.dark ? 0 : 0.12), radius: 7, x: 0, y: 3)
            )
            .overlay(
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .stroke(edge ?? p.b100.opacity(0.7), lineWidth: 1)
            )
    }
}

extension View {
    func card(edge: Color? = nil) -> some View { modifier(CardSkin(edge: edge)) }

    /// يوسّع مساحةَ اللمس حولَ زرٍّ صغير (إرشادُ آبل: ٤٤ نقطةً على الأقلّ) دون أن يتغيّر شكلُه
    /// ولا مكانُه — حشوةٌ للّمس ثمّ حشوةٌ سالبةٌ تُرجع المقاس.
    func tapArea(_ extra: CGFloat = 6) -> some View {
        padding(extra).contentShape(Rectangle()).padding(-extra)
    }
}

/// رقاقةٌ صغيرة — للمقدار والباب.
struct Chip: View {
    @Environment(\.palette) private var p
    let text: String
    var color: Color? = nil
    var size: CGFloat = 12

    /// كـ`.chip` في الموقع: ١٢ بوزنٍ متوسّط، وبحشوةٍ أوسع قليلاً.
    var body: some View {
        Text(text)
            .font(.app(size: size, weight: .medium))
            .foregroundColor(color ?? p.b700)
            .lineLimit(1)
            .padding(.horizontal, 10)
            .padding(.vertical, 4)
            .background(Capsule().fill(p.b50))
    }
}

/// زرٌّ بلا إطارٍ ظاهر يُضيء عند اللمس.
struct Pressable: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .opacity(configuration.isPressed ? 0.6 : 1)
            .scaleEffect(configuration.isPressed ? 0.985 : 1)
            .animation(.easeOut(duration: 0.12), value: configuration.isPressed)
    }
}

/// شريطُ تقدّمٍ يمتلئ من اليمين.
struct Track: View {
    let value: Double
    let fill: Color
    let rest: Color
    var height: CGFloat = 6

    var body: some View {
        GeometryReader { geo in
            ZStack(alignment: .leading) {
                Capsule().fill(rest)
                Capsule().fill(fill)
                    .frame(width: max(0, min(1, value)) * geo.size.width)
            }
        }
        .frame(height: height)
        .environment(\.layoutDirection, .rightToLeft)
    }
}
