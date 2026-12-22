import SwiftUI
import UIKit

// MARK: - قطعُ التصميم الجديد — كـ`Kit.kt` في أندرويد

/// بطاقةٌ مسطّحة: سطحٌ وحدٌّ رمليٌّ خفيف بلا ظلّ.
struct FlatSkin: ViewModifier {
    @Environment(\.palette) private var p
    var fill: Color?
    var radius: CGFloat
    var line: Color?

    func body(content: Content) -> some View {
        content
            .background(RoundedRectangle(cornerRadius: radius, style: .continuous).fill(fill ?? p.surface))
            .overlay(RoundedRectangle(cornerRadius: radius, style: .continuous).stroke(line ?? p.panelLine, lineWidth: 1))
    }
}

extension View {
    func flat(_ fill: Color? = nil, radius: CGFloat = 16, line: Color? = nil) -> some View {
        modifier(FlatSkin(fill: fill, radius: radius, line: line))
    }

    /// يأخذ العرضَ كلَّه من البداية.
    func lead() -> some View { frame(maxWidth: .infinity, alignment: .leading) }
}

/// رقمٌ عربيّ — «١٢».
func arNum(_ n: Int) -> String { LibGroup.num(n) }

/// خطٌّ فاصل.
struct Hr: View {
    @Environment(\.palette) private var p
    var color: Color? = nil
    var body: some View { Rectangle().fill(color ?? p.sand200.opacity(0.6)).frame(height: 1) }
}

/// أيقونةٌ وحدَها زرّاً — ولمسُها ٤٤ وإن صغُر رسمُها.
struct GlyphButton: View {
    let mark: Mark
    let label: String
    var size: CGFloat = 20
    var box: CGFloat = 44
    var color: Color? = nil
    var bg: Color = .clear
    var radius: CGFloat = 12
    let tap: () -> Void
    @Environment(\.palette) private var p

    init(_ mark: Mark, _ label: String, size: CGFloat = 20, box: CGFloat = 44, color: Color? = nil,
         bg: Color = .clear, radius: CGFloat = 12, tap: @escaping () -> Void) {
        self.mark = mark
        self.label = label
        self.size = size
        self.box = box
        self.color = color
        self.bg = bg
        self.radius = radius
        self.tap = tap
    }

    var body: some View {
        Button(action: tap) {
            Glyph(mark, size, color ?? p.b700)
                .frame(width: box, height: box)
                .background(RoundedRectangle(cornerRadius: radius).fill(bg))
                .tapArea(max(0, (44 - box) / 2))
        }
        .buttonStyle(Pressable())
        .accessibilityLabel(label)
    }
}

/// مربّعٌ ملوّنٌ فيه أيقونة.
struct IconTile: View {
    let mark: Mark
    let tint: Color
    let bg: Color
    var box: CGFloat = 44
    var size: CGFloat = 22
    var radius: CGFloat = 16

    var body: some View {
        Glyph(mark, size, tint)
            .frame(width: box, height: box)
            .background(RoundedRectangle(cornerRadius: radius, style: .continuous).fill(bg))
    }
}

/// زرٌّ ممتلئ أو هادئ.
struct SolidButton: View {
    @Environment(\.palette) private var p
    let label: String
    var mark: Mark? = nil
    var main = true
    var size: CGFloat = 14
    var height: CGFloat = 44
    var wide = false
    var busy = false
    let tap: () -> Void

    var body: some View {
        Button(action: tap) {
            HStack(spacing: 8) {
                if busy { ProgressView().tint(main ? p.onPrimary : p.b700) }
                if let mark { Glyph(mark, 18, main ? p.onPrimary : p.b700) }
                Text(label).font(.app(size: size, weight: .bold)).foregroundColor(main ? p.onPrimary : p.b700)
                    .lineLimit(1).minimumScaleFactor(0.8)
            }
            .padding(.horizontal, 16)
            .frame(maxWidth: wide ? .infinity : nil, minHeight: height)
            .background(RoundedRectangle(cornerRadius: 12).fill(main ? p.primary : p.b50))
        }
        .buttonStyle(Pressable())
        .disabled(busy)
    }
}

/// زرٌّ بحدٍّ أخضرَ بلا ملء.
struct OutlineButton: View {
    @Environment(\.palette) private var p
    let label: String
    var mark: Mark? = nil
    var size: CGFloat = 14
    var height: CGFloat = 48
    var wide = true
    let tap: () -> Void

    var body: some View {
        Button(action: tap) {
            HStack(spacing: 8) {
                if let mark { Glyph(mark, 18, p.b700) }
                Text(label).font(.app(size: size, weight: .bold)).foregroundColor(p.b700).lineLimit(1).minimumScaleFactor(0.8)
            }
            .padding(.horizontal, 16)
            .frame(maxWidth: wide ? .infinity : nil, minHeight: height)
            .flat(radius: 12, line: p.b200)
        }
        .buttonStyle(Pressable())
    }
}

/// رقاقةُ اختيار — ممتلئةٌ حين تُختار.
struct Choice: View {
    @Environment(\.palette) private var p
    let label: String
    let on: Bool
    var mark: Mark? = nil
    var height: CGFloat = 44
    var radius: CGFloat = 999
    var size: CGFloat = 14
    let tap: () -> Void

    var body: some View {
        Button(action: tap) {
            HStack(spacing: 6) {
                if let mark { Glyph(mark, 16, on ? p.onPrimary : p.b700) }
                Text(label).font(.app(size: size, weight: .bold)).foregroundColor(on ? p.onPrimary : p.b700).lineLimit(1)
            }
            .padding(.horizontal, radius > 100 ? 16 : 12)
            .frame(height: height)
            .flat(on ? p.primary : p.surface, radius: min(radius, height / 2), line: on ? p.primary : p.sand200)
        }
        .buttonStyle(Pressable())
        .accessibilityAddTraits(on ? .isSelected : [])
    }
}

/// دائرةٌ تدور ما دام الشيءُ يُجلب.
struct Spinner: View {
    var size: CGFloat = 20
    let color: Color
    @State private var turn = false

    var body: some View {
        Circle().trim(from: 0, to: 0.25)
            .stroke(color, style: StrokeStyle(lineWidth: size / 10, lineCap: .round))
            .frame(width: size * 0.75, height: size * 0.75)
            .rotationEffect(.degrees(turn ? 360 : 0))
            .animation(.linear(duration: 0.9).repeatForever(autoreverses: false), value: turn)
            .onAppear { turn = true }
            .frame(width: size, height: size)
            .accessibilityHidden(true)
    }
}

/// رأسُ النافذة السفليّة ومحتواها — كـ`Sheet` في أندرويد.
struct SheetBox<Content: View>: View {
    @Environment(\.palette) private var p
    @Environment(\.dismiss) private var dismiss
    let title: String
    var foot: AnyView? = nil
    @ViewBuilder let content: () -> Content

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Text(title).font(.display(size: 15)).foregroundColor(p.b800).lineLimit(1)
                Spacer()
                GlyphButton(Ic.close, "إغلاق", color: p.b600) { dismiss() }
            }
            .padding(.leading, 20).padding(.trailing, 8).padding(.top, 10).padding(.bottom, 4)
            Hr(color: p.sand200.opacity(0.7))
            ScrollView {
                VStack(alignment: .leading, spacing: 0) { content() }
                    .padding(.horizontal, 20).padding(.top, 14).padding(.bottom, 20)
                    .lead()
            }
            .scrollDismissesKeyboard(.interactively)
            if let foot {
                Hr(color: p.sand200.opacity(0.7))
                foot.padding(.horizontal, 20).padding(.vertical, 12)
            }
        }
        .background(p.surface.ignoresSafeArea())
        .environment(\.layoutDirection, .rightToLeft)
        .presentationDragIndicator(.hidden)
    }
}

/// حقلُ إدخالٍ بهيئة التصميم الجديد.
struct Field: View {
    @Environment(\.palette) private var p
    let hint: String
    @Binding var text: String
    var lines = 1
    var max = 0

    var body: some View {
        Group {
            if lines > 1 {
                TextField(hint, text: $text, axis: .vertical).lineLimit(lines...10)
            } else {
                TextField(hint, text: $text)
            }
        }
        .font(.app(size: 15))
        .foregroundColor(p.b800)
        .padding(.horizontal, 14).padding(.vertical, 12)
        .frame(minHeight: 48)
        .flat(radius: 12, line: p.b200)
        .onChange(of: text) { new in
            if max > 0, new.count > max { text = String(new.prefix(max)) }
        }
    }
}

/// حقلُ البحث: عدسةٌ ونصٌّ وزرُّ مسح.
struct SearchBox: View {
    @Environment(\.palette) private var p
    let hint: String
    @Binding var text: String
    var height: CGFloat = 48

    var body: some View {
        HStack(spacing: 10) {
            Glyph(Ic.search, 20, p.b600)
            TextField(hint, text: $text)
                .font(.app(size: 16)).foregroundColor(p.b800)
                .submitLabel(.search)
                .autocorrectionDisabled()
            if !text.isEmpty {
                GlyphButton(Ic.close, "امسح البحث", size: 16, box: 32, color: p.b600) { text = "" }
            }
        }
        .padding(.leading, 14).padding(.trailing, 8)
        .frame(height: height)
        .flat(line: p.sand200)
    }
}

/// حالةٌ خالية: سطرٌ في بطاقةٍ هادئة.
struct BlankCard: View {
    @Environment(\.palette) private var p
    let text: String

    var body: some View {
        Text(text).font(.app(size: 14)).foregroundColor(p.b700).lineSpacing(5)
            .multilineTextAlignment(.center)
            .frame(maxWidth: .infinity)
            .padding(.horizontal, 24).padding(.vertical, 40)
            .flat()
    }
}

/// هياكلُ السطور قبل وصول البيانات.
struct Bones: View {
    @Environment(\.palette) private var p
    var n = 6

    var body: some View {
        VStack(spacing: 0) {
            ForEach(0..<n, id: \.self) { i in
                if i > 0 { Hr() }
                HStack(spacing: 12) {
                    RoundedRectangle(cornerRadius: 12).fill(p.b50).frame(width: 48, height: 48)
                    VStack(alignment: .leading, spacing: 8) {
                        RoundedRectangle(cornerRadius: 4).fill(p.b50).frame(width: 190, height: 14)
                        RoundedRectangle(cornerRadius: 4).fill(p.b50).frame(width: 96, height: 12)
                    }
                    Spacer(minLength: 0)
                }
                .padding(12)
            }
        }
        .flat()
        .accessibilityLabel("جارٍ الجلب")
    }
}

/// الحروفُ الأولى لمن لا صورةَ له — «أ م».
func initials(_ name: String) -> String {
    let words = name.split(whereSeparator: \.isWhitespace).prefix(2)
    if words.isEmpty { return "؟" }
    return words.map { w -> String in
        let s = String(w)
        return String((s.count > 3 && s.hasPrefix("ال") ? String(s.dropFirst(2)) : s).prefix(1))
    }.joined()
}

/// وجهُ العضو: صورتُه أو حرفاه، ونقطةُ الحضور.
struct Face: View {
    @Environment(\.palette) private var p
    let name: String
    let url: String
    let size: CGFloat
    var online = false
    var ring: Color? = nil

    var body: some View {
        ZStack {
            Circle().fill(p.b100)
            Text(initials(name)).font(.app(size: Swift.max(11, size / 2.6), weight: .bold)).foregroundColor(p.b700)
            if let u = absURL(url) {
                AsyncImage(url: u) { $0.resizable().scaledToFill() } placeholder: { Color.clear }
            }
        }
        .frame(width: size, height: size)
        .clipShape(Circle())
        .overlay(alignment: .bottomTrailing) {
            if online {
                let d = Swift.max(8, size * 0.26)
                Circle().fill(Color(hex: 0x10B981)).frame(width: d, height: d)
                    .overlay(Circle().stroke(ring ?? p.surface, lineWidth: 2))
            }
        }
        .accessibilityHidden(true)
    }
}

/// رسالةٌ عابرةٌ أسفلَ الشاشة — كـ`toast` في أندرويد.
@MainActor
enum Toast {
    static func show(_ text: String) {
        guard !text.isEmpty else { return }
        let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
        guard let w = scenes.flatMap(\.windows).first(where: \.isKeyWindow) else { return }
        let l = UILabel()
        l.text = text
        l.numberOfLines = 0
        l.textAlignment = .center
        l.textColor = .white
        l.font = UIFont(name: "Tajawal-Medium", size: 14 * Typeface.scale) ?? .systemFont(ofSize: 14)
        let box = UIView()
        box.backgroundColor = UIColor(red: 0.12, green: 0.16, blue: 0.14, alpha: 0.94)
        box.layer.cornerRadius = 14
        box.isUserInteractionEnabled = false
        box.addSubview(l)
        let maxW = min(w.bounds.width - 64, 420)
        let s = l.sizeThatFits(CGSize(width: maxW - 32, height: 400))
        box.frame = CGRect(x: (w.bounds.width - s.width - 32) / 2,
                           y: w.bounds.height - w.safeAreaInsets.bottom - 96 - s.height,
                           width: s.width + 32, height: s.height + 22)
        l.frame = CGRect(x: 16, y: 11, width: s.width, height: s.height)
        w.addSubview(box)
        box.alpha = 0
        UIView.animate(withDuration: 0.2) { box.alpha = 1 }
        UIView.animate(withDuration: 0.3, delay: 2.6, options: []) { box.alpha = 0 } completion: { _ in box.removeFromSuperview() }
        UIAccessibility.post(notification: .announcement, argument: text)
    }
}

/// قيمٌ صغيرةٌ تُحفظ في الجهاز (سرعةُ المشغّل وموضعُ القراءة…) — تُمحى عند الخروج من الحساب.
enum Keep {
    private static let head = "keep."
    static func get(_ k: String) -> String { UserDefaults.standard.string(forKey: head + k) ?? "" }
    static func put(_ k: String, _ v: String) { UserDefaults.standard.set(v, forKey: head + k) }
    static func num(_ k: String) -> Double { Double(get(k)) ?? 0 }
    static func wipe() {
        for k in UserDefaults.standard.dictionaryRepresentation().keys where k.hasPrefix(head) {
            UserDefaults.standard.removeObject(forKey: k)
        }
    }
}
