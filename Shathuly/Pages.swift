import SwiftUI
import UIKit

// MARK: - قطعُ الصفحات الفرعيّة — رأسٌ بزرّ رجوع، وأقسامٌ، وسطورُ «اسمٌ: قيمة»

/// رأسُ صفحةٍ فرعيّة (صفحةُ العضو، التنبيهات، البحث…): زرُّ رجوعٍ وعنوان.
struct PageHeader: View {
    @EnvironmentObject private var shell: Shell
    @Environment(\.palette) private var p
    let title: String
    var trailing: AnyView? = nil
    /// صفحةٌ بلا عنوان (العضوُ والمادّة) رجوعُها رابطٌ نصّيٌّ كالموقع: «← رجوع» و«← المكتبة».
    var backLabel: String = "رجوع"

    var body: some View {
        HStack(spacing: 10) {
            if title.isEmpty {
                Button { shell.back() } label: {
                    Text("← " + backLabel)
                        .font(.app(size: 12, weight: .semibold))
                        .foregroundColor(p.b500)
                        .padding(.vertical, 8)
                }
                .buttonStyle(Pressable())
            } else {
                Button { shell.back() } label: {
                    Image(systemName: "chevron.right")
                        .font(.app(size: 17, weight: .semibold))
                        .foregroundColor(p.b500)
                        .frame(width: 36, height: 36)
                        .background(Circle().fill(p.b50))
                }
                .buttonStyle(Pressable())
                .accessibilityLabel("رجوع")
            }
            Text(title)
                .font(.display(size: 20, weight: .bold))
                .foregroundColor(p.b800)
                .lineLimit(1)
            Spacer(minLength: 0)
            if let trailing { trailing }
        }
    }
}

/// الصفحةُ الفرعيّة كلُّها: رأسٌ ثابت، وتحته محتوى يُمرَّر بعرضٍ مقروء.
struct SubPage<Content: View>: View {
    @Environment(\.palette) private var p
    let title: String
    var trailing: AnyView? = nil
    var backLabel: String = "رجوع"
    var refresh: (() async -> Void)? = nil
    @ViewBuilder let content: () -> Content

    var body: some View {
        VStack(spacing: 0) {
            PageHeader(title: title, trailing: trailing, backLabel: backLabel)
                .padding(.horizontal, 14)
                .padding(.top, 10)
                .padding(.bottom, 8)
                .frame(maxWidth: 720)
                .frame(maxWidth: .infinity)
                .background(p.bg)
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    content()
                }
                .padding(.horizontal, 14)
                .padding(.top, 6)
                .padding(.bottom, 28)
                .frame(maxWidth: 720)
                .frame(maxWidth: .infinity)
            }
            .scrollDismissesKeyboard(.interactively)
            .refreshable { if let refresh { await refresh() } }
        }
        .background(p.bg.ignoresSafeArea())
    }
}

/// قسمٌ في بطاقة: عنوانٌ صغيرٌ فوق محتواه.
struct Panel<Content: View>: View {
    @Environment(\.palette) private var p
    let title: String
    var note: String = ""
    @ViewBuilder let content: () -> Content

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            if !title.isEmpty {
                Text(title).font(.display(size: 14.5, weight: .bold)).foregroundColor(p.b700)
            }
            if !note.isEmpty {
                Text(note).font(.app(size: 12)).foregroundColor(p.b500)
                    .fixedSize(horizontal: false, vertical: true)
            }
            content()
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .card()
    }
}

/// سطرُ «اسمٌ: قيمة» — ويُترك إن خلت القيمة.
struct InfoRow: View {
    @Environment(\.palette) private var p
    let label: String
    let value: String

    var body: some View {
        if !value.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            VStack(alignment: .leading, spacing: 2) {
                Text(label).font(.app(size: 11.5)).foregroundColor(p.b500)
                Text(value).font(.app(size: 14)).foregroundColor(p.b800)
                    .fixedSize(horizontal: false, vertical: true)
                    .textSelection(.enabled)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }
}

/// سطرُ خطأٍ أو نجاحٍ تحت نموذج.
struct FormNote: View {
    @Environment(\.palette) private var p
    let text: String
    var ok = false

    var body: some View {
        if !text.isEmpty {
            Text(text)
                .font(.app(size: 12.5))
                .foregroundColor(ok ? p.b600 : p.errFg)
                .padding(.horizontal, 12).padding(.vertical, 9)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(RoundedRectangle(cornerRadius: 12).fill(ok ? p.b50 : p.errBg))
        }
    }
}

/// الزرُّ العريض الأخضر — للحفظ والإرسال.
struct WideButton: View {
    @Environment(\.palette) private var p
    let label: String
    var busy = false
    var danger = false
    var secondary = false
    let tap: () -> Void

    var body: some View {
        Button(action: tap) {
            /* كـ`.btn-primary` و`.btn-ghost` في الموقع: زوايا ١٢ وخطٌّ ١٤ */
            HStack(spacing: 8) {
                if busy { ProgressView().tint(secondary ? p.b600 : .white) }
                Text(label).font(.app(size: 14, weight: .semibold))
            }
            .foregroundColor(secondary ? (danger ? p.errFg : p.b700) : .white)
            .frame(maxWidth: .infinity)
            .padding(.vertical, 11)
            .background(
                RoundedRectangle(cornerRadius: 12)
                    .fill(secondary ? (danger ? p.errBg : p.b50) : (danger ? p.errFg : p.primary))
                    .shadow(color: secondary ? .clear : p.shadowTone.opacity(p.dark ? 0 : 0.12), radius: 6, x: 0, y: 3)
            )
        }
        .buttonStyle(Pressable())
        .disabled(busy)
    }
}

extension Dictionary where Key == String, Value == Any {
    /// قائمةُ نصوص — `["a","b"]`.
    func strings(_ k: String) -> [String] {
        (self[k] as? [Any])?.compactMap { $0 as? String } ?? []
    }
}

/// نداءٌ بجلسة الموقع — والخطأُ نصٌّ يُعرض.
enum Net {
    static func get(_ path: String) async throws -> JSON {
        try await Api.call("GET", path, cookie: await Api.cookie())
    }

    static func send(_ method: String, _ path: String, _ body: JSON = [:]) async throws -> JSON {
        try await Api.call(method, path, body: body, cookie: await Api.cookie())
    }

    static func message(_ e: Error) -> String {
        let m = (e as? ApiError)?.message ?? ""
        return m.isEmpty ? "تعذّر الاتّصال — حاول مرّةً أخرى" : m
    }

    /// رفعُ ملفٍّ واحدٍ في حقل `file` — كما يرفع الموقعُ الصورةَ والإجازات.
    static func upload(_ path: String, data: Data, filename: String, mime: String) async throws -> JSON {
        guard let url = URL(string: Site.origin + path) else { throw ApiError(code: 0, message: "لا اتّصال") }
        let boundary = "Boundary-\(UUID().uuidString)"
        var req = URLRequest(url: url)
        req.httpMethod = "POST"
        req.timeoutInterval = 90
        req.setValue("multipart/form-data; boundary=\(boundary)", forHTTPHeaderField: "Content-Type")
        req.setValue("application/json", forHTTPHeaderField: "Accept")
        req.setValue("ShathulyNative " + Site.userAgentTag, forHTTPHeaderField: "User-Agent")
        if let c = await Api.cookie() { req.setValue(c, forHTTPHeaderField: "Cookie") }
        var body = Data()
        body.append(Data("--\(boundary)\r\n".utf8))
        body.append(Data("Content-Disposition: form-data; name=\"file\"; filename=\"\(filename)\"\r\n".utf8))
        body.append(Data("Content-Type: \(mime)\r\n\r\n".utf8))
        body.append(data)
        body.append(Data("\r\n--\(boundary)--\r\n".utf8))
        req.httpBody = body
        let result: (Data, URLResponse)
        do {
            result = try await URLSession.shared.data(for: req)
        } catch {
            throw ApiError(code: 0, message: "لا اتّصال")
        }
        let code = (result.1 as? HTTPURLResponse)?.statusCode ?? 0
        let json = ((try? JSONSerialization.jsonObject(with: result.0)) as? JSON) ?? [:]
        if code < 200 || code >= 300 { throw ApiError(code: code, message: json.str("error")) }
        return json
    }
}

/// تصغيرُ الصور قبل رفعها.
enum Pic {
    /// مربّعٌ من وسط الصورة — للصورة الشخصيّة.
    static func square(_ img: UIImage, side: CGFloat = 1024) -> Data? {
        let w = img.size.width, h = img.size.height
        let s = min(w, h)
        guard s > 0 else { return nil }
        let k = side / s
        let dw = w * k, dh = h * k
        let fmt = UIGraphicsImageRendererFormat()
        fmt.scale = 1
        let out = UIGraphicsImageRenderer(size: CGSize(width: side, height: side), format: fmt).image { _ in
            img.draw(in: CGRect(x: (side - dw) / 2, y: (side - dh) / 2, width: dw, height: dh))
        }
        return out.jpegData(compressionQuality: 0.85)
    }

    /// الصورةُ كاملةً بأطولِ ضلعٍ لا يزيد على `side` — لصور الإجازات.
    static func shrink(_ img: UIImage, side: CGFloat = 2000) -> Data? {
        let w = img.size.width, h = img.size.height
        guard w > 0, h > 0 else { return nil }
        let k = min(1, side / max(w, h))
        let size = CGSize(width: (w * k).rounded(), height: (h * k).rounded())
        let fmt = UIGraphicsImageRendererFormat()
        fmt.scale = 1
        let out = UIGraphicsImageRenderer(size: size, format: fmt).image { _ in
            img.draw(in: CGRect(origin: .zero, size: size))
        }
        return out.jpegData(compressionQuality: 0.85)
    }
}

// MARK: - قطعٌ على صورة عناصر الموقع

/// صفٌّ يلتفّ إلى سطرٍ جديد إذا ضاق — كـ`flex-wrap` في الموقع.
struct Flow: Layout {
    var spacing: CGFloat = 6
    var lineSpacing: CGFloat = 6

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let width = proposal.width ?? .infinity
        var x: CGFloat = 0, y: CGFloat = 0, line: CGFloat = 0, widest: CGFloat = 0
        for v in subviews {
            let s = v.sizeThatFits(.unspecified)
            if x > 0 && x + s.width > width {
                y += line + lineSpacing
                x = 0
                line = 0
            }
            x += s.width + spacing
            line = max(line, s.height)
            widest = max(widest, x - spacing)
        }
        return CGSize(width: proposal.width ?? widest, height: y + line)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        /* يُرصف من البداية؛ وSwiftUI يقلب التخطيطَ وحده في العربيّة فيبدأ من اليمين كالموقع —
           (قلبُه هنا مرّةً أخرى كان يعكس الترتيب) */
        var x: CGFloat = 0, y: CGFloat = 0, line: CGFloat = 0
        for v in subviews {
            let s = v.sizeThatFits(.unspecified)
            if x > 0 && x + s.width > bounds.width {
                y += line + lineSpacing
                x = 0
                line = 0
            }
            v.place(at: CGPoint(x: bounds.minX + x, y: bounds.minY + y), proposal: ProposedViewSize(s))
            x += s.width + spacing
            line = max(line, s.height)
        }
    }
}

/// صندوقُ اختيارٍ كـ`<select>` في الموقع — يُوضع لافتةً لقائمة.
struct SelectBox: View {
    @Environment(\.palette) private var p
    let text: String
    var wide = false
    /// خياراتُ القائمة كلُّها — فيتّسع الصندوقُ لأطولها كما يفعل `<select>` في المتصفّح.
    var options: [String] = []

    var body: some View {
        HStack(spacing: 6) {
            ZStack(alignment: .leading) {
                ForEach(options, id: \.self) { o in
                    Text(o).font(.app(size: 12.5)).lineLimit(1).hidden()
                }
                Text(text).font(.app(size: 12.5)).foregroundColor(p.b800).lineLimit(1)
            }
            if wide { Spacer(minLength: 0) }
            Image(systemName: "chevron.down").font(.app(size: 9, weight: .bold)).foregroundColor(p.b500)
        }
        .padding(.horizontal, 10).padding(.vertical, 8)
        .frame(maxWidth: wide ? .infinity : nil)
        .background(RoundedRectangle(cornerRadius: 12).fill(p.surface))
        .overlay(RoundedRectangle(cornerRadius: 12).stroke(p.b200, lineWidth: 1))
        .tapArea(6)
    }
}

/// حقلُ إدخالٍ كـ`.input` في الموقع.
struct InputBox: View {
    @Environment(\.palette) private var p
    let hint: String
    @Binding var text: String

    var body: some View {
        TextField(hint, text: $text)
            .font(.app(size: 14))
            .padding(.horizontal, 12).padding(.vertical, 9)
            .background(RoundedRectangle(cornerRadius: 12).fill(p.surface))
            .overlay(RoundedRectangle(cornerRadius: 12).stroke(p.b200, lineWidth: 1))
    }
}

/// زرٌّ نصّيٌّ صغير — كأزرار التصفية في الموقع، ويتلوّن إذا فُعّل.
struct TextToggle: View {
    @Environment(\.palette) private var p
    let label: String
    var on = false
    var onBg: Color? = nil
    var onFg: Color? = nil
    let tap: () -> Void

    var body: some View {
        Button(action: tap) {
            Text(label)
                .font(.app(size: 12, weight: .semibold))
                .foregroundColor(on ? (onFg ?? p.b700) : p.b500)
                .padding(.horizontal, 10).padding(.vertical, 7)
                .background(RoundedRectangle(cornerRadius: 12).fill(on ? (onBg ?? p.b50) : Color.clear))
                .tapArea(7)
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(on ? .isSelected : [])
    }
}

/// شريطُ الأعلى كرأس الموقع (`AppShell`): الشعارُ في البداية، وفي الطرف الآخر البحثُ
/// والتنبيهاتُ والوضعُ الليليّ وصورتُك والخروج — فلا يختفي الرأسُ بين صفحةٍ من الموقع
/// وشاشةٍ أصليّة.
struct TopBar: View {
    @EnvironmentObject private var shell: Shell
    @EnvironmentObject private var repo: Repo
    @Environment(\.palette) private var p
    @State private var askOut = false

    var body: some View {
        HStack(spacing: 8) {
            Button { shell.go("/dashboard") } label: {
                Image("Logo").resizable().scaledToFit().frame(width: 36, height: 36).tapArea(4)
            }
            .buttonStyle(Pressable())
            .accessibilityLabel(Site.name)
            Spacer(minLength: 8)
            icon("magnifyingglass", "البحث", on: shell.path == "/search") { shell.go("/search") }
            icon("bell", "التنبيهات", on: shell.path == "/notifications") { shell.go("/notifications") }
            icon(shell.dark ? "sun.max" : "moon", "الوضع الليلي") { shell.toggleDark() }
            Button { shell.go("/profile") } label: {
                Avatar(url: repo.snap?.avatar ?? "", size: 34).tapArea(5)
            }
            .buttonStyle(Pressable())
            .accessibilityLabel("حسابي")
            icon("rectangle.portrait.and.arrow.right", "تسجيل الخروج") { askOut = true }
        }
        .padding(.horizontal, 16)
        .frame(height: 64)
        /* كرأس الموقع (`max-w-6xl`): يجتمع في الوسط على الشاشات العريضة كالآيباد */
        .frame(maxWidth: 1152)
        .frame(maxWidth: .infinity)
        .background(
            p.surface.opacity(0.92)
                .background(.ultraThinMaterial)
                .ignoresSafeArea(edges: .top)
        )
        .overlay(alignment: .bottom) { Rectangle().fill(p.b100).frame(height: 1) }
        .confirmationDialog("الخروج من الحساب؟", isPresented: $askOut, titleVisibility: .visible) {
            Button("تسجيل الخروج", role: .destructive) { shell.signOut() }
            Button("إلغاء", role: .cancel) {}
        }
    }

    private func icon(_ symbol: String, _ label: String, on: Bool = false, _ tap: @escaping () -> Void) -> some View {
        Button(action: tap) {
            Image(systemName: symbol)
                .font(.app(size: 18))
                .foregroundColor(on ? p.b700 : p.b400)
                .frame(width: 38, height: 38)
                .background(RoundedRectangle(cornerRadius: 12).fill(on ? p.b50 : Color.clear))
                .tapArea(3)
        }
        .buttonStyle(Pressable())
        .accessibilityLabel(label)
        .accessibilityAddTraits(on ? .isSelected : [])
    }
}
