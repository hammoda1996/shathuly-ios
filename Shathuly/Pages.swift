import SwiftUI

// MARK: - قطعُ الصفحات الفرعيّة — رأسٌ بزرّ رجوع، وأقسامٌ، وسطورُ «اسمٌ: قيمة»

/// رأسُ صفحةٍ فرعيّة (صفحةُ العضو، التنبيهات، البحث…): زرُّ رجوعٍ وعنوان.
struct PageHeader: View {
    @EnvironmentObject private var shell: Shell
    @Environment(\.palette) private var p
    let title: String
    var trailing: AnyView? = nil

    var body: some View {
        HStack(spacing: 10) {
            Button { shell.back() } label: {
                Image(systemName: "chevron.right")
                    .font(.system(size: 17, weight: .semibold))
                    .foregroundColor(p.b500)
                    .frame(width: 36, height: 36)
                    .background(Circle().fill(p.b50))
            }
            .buttonStyle(Pressable())
            .accessibilityLabel("رجوع")
            Text(title)
                .font(.system(size: 19, weight: .bold))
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
    var refresh: (() async -> Void)? = nil
    @ViewBuilder let content: () -> Content

    var body: some View {
        VStack(spacing: 0) {
            PageHeader(title: title, trailing: trailing)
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
                Text(title).font(.system(size: 14.5, weight: .bold)).foregroundColor(p.b700)
            }
            if !note.isEmpty {
                Text(note).font(.system(size: 12)).foregroundColor(p.b500)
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
                Text(label).font(.system(size: 11.5)).foregroundColor(p.b500)
                Text(value).font(.system(size: 14)).foregroundColor(p.b800)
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
                .font(.system(size: 12.5))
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
            HStack(spacing: 8) {
                if busy { ProgressView().tint(secondary ? p.b600 : .white) }
                Text(label).font(.system(size: 14.5, weight: .bold))
            }
            .foregroundColor(secondary ? (danger ? p.errFg : p.b700) : .white)
            .frame(maxWidth: .infinity)
            .padding(.vertical, 12)
            .background(
                RoundedRectangle(cornerRadius: 14)
                    .fill(secondary ? (danger ? p.errBg : p.b50) : (danger ? p.errFg : p.primary))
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
}
