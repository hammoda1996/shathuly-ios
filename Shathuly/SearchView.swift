import SwiftUI

/// نتيجةٌ من البحث الواحد (`/api/search`) — مجلسٌ أو مادّةٌ أو عضو.
struct Hit: Identifiable, Hashable {
    let kind: String
    let id: String
    let title: String
    let subtitle: String
    let url: String
    var key: String { kind + id }
}

/// البحثُ أصليّاً — كـ`SearchScreen.kt`: كلمةٌ واحدةٌ تبحث في المجالس والمكتبة
/// والأعضاء معاً، والنتائجُ مقسومةٌ بأبوابها.
struct SearchView: View {
    @EnvironmentObject private var shell: Shell
    @Environment(\.palette) private var p
    @State private var q = ""
    @State private var hits: [Hit] = []
    @State private var searching = false
    @State private var error = ""
    @FocusState private var focused: Bool

    var body: some View {
        SubPage(title: "البحث") {
            /* كالموقع: حقلٌ كـ`.input`، وتحته شرحُ البحث سطراً لا بطاقة */
            HStack(spacing: 8) {
                TextField("ابحث في المجالس والمكتبة والأعضاء...", text: $q)
                    .font(.app(size: 14))
                    .submitLabel(.search)
                    .focused($focused)
                if !q.isEmpty {
                    Button { q = "" } label: { Image(systemName: "xmark.circle.fill").foregroundColor(p.b300) }
                }
            }
            .padding(.horizontal, 14).padding(.vertical, 11)
            .background(RoundedRectangle(cornerRadius: 12).fill(p.surface))
            .overlay(RoundedRectangle(cornerRadius: 12).stroke(p.b200, lineWidth: 1))

            let needle = q.trimmingCharacters(in: .whitespaces)
            if needle.count < 2 {
                Text("اكتب حرفين فأكثر. والبحث لا يفرّق بين الهمزات ولا بين التاء المربوطة والهاء، فاكتب كما تشاء.")
                    .font(.app(size: 12)).foregroundColor(p.b400)
                    .fixedSize(horizontal: false, vertical: true)
            } else if !error.isEmpty {
                EmptyCard(text: error)
            } else if searching && hits.isEmpty {
                EmptyCard(text: "جارٍ البحث…")
            } else if hits.isEmpty {
                EmptyCard(text: "لا نتائج لـ«\(needle)».")
            } else {
                group("المجالس", "majlis")
                group("المكتبة", "library")
                group("الأعضاء", "member")
            }
        }
        .task(id: q) { await run() }
        .onAppear { focused = true }
    }

    @ViewBuilder
    private func group(_ title: String, _ kind: String) -> some View {
        let list = hits.filter { $0.kind == kind }
        if !list.isEmpty {
            Text("\u{200F}\(title) (\(list.count))")
                .font(.app(size: 13, weight: .bold)).foregroundColor(p.b600)
                .padding(.top, 4)
            ForEach(list, id: \.key) { h in
                Button { shell.go(h.url) } label: {
                    HStack(spacing: 12) {
                        Image(systemName: kind == "majlis" ? "person.3" : kind == "library" ? "books.vertical" : "person")
                            .font(.app(size: 16))
                            .foregroundColor(p.b500)
                            .frame(width: 38, height: 38)
                            .background(RoundedRectangle(cornerRadius: 12).fill(p.b50))
                        VStack(alignment: .leading, spacing: 2) {
                            Text(h.title).font(.app(size: 14, weight: .bold)).foregroundColor(p.b800).lineLimit(2)
                            if !h.subtitle.isEmpty {
                                Text(h.subtitle).font(.app(size: 11.5)).foregroundColor(p.b500).lineLimit(2)
                            }
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        Image(systemName: "chevron.left").font(.app(size: 12, weight: .semibold)).foregroundColor(p.b300)
                    }
                    .padding(12)
                    .card()
                }
                .buttonStyle(Pressable())
            }
        }
    }

    private func run() async {
        let needle = q.trimmingCharacters(in: .whitespaces)
        error = ""
        guard needle.count >= 2 else {
            hits = []
            return
        }
        /* تمهّلٌ يسير — فلا يُسأل الخادمُ مع كلّ حرف */
        try? await Task.sleep(nanoseconds: 350_000_000)
        if Task.isCancelled { return }
        searching = true
        defer { searching = false }
        var safe = CharacterSet.urlQueryAllowed
        safe.remove(charactersIn: "&+=#?")
        let enc = needle.addingPercentEncoding(withAllowedCharacters: safe) ?? needle
        do {
            let o = try await Net.get("/api/search?q=\(enc)")
            if Task.isCancelled { return }
            hits = o.arr("hits").map {
                Hit(kind: $0.str("kind"), id: $0.str("id"), title: $0.str("title"),
                    subtitle: $0.str("subtitle"), url: $0.str("url"))
            }
        } catch {
            if !Task.isCancelled { self.error = Net.message(error) }
        }
    }
}
