import SwiftUI

/// قطعةٌ من القوانين (`blocks` في `/api/rules`): عنوانٌ أو فقرةٌ أو قائمة.
struct RuleBlock: Identifiable {
    let id: Int
    let kind: String
    let text: String
    let items: [String]
}

/// قوانينُ الملتقى أصليّةً — كـ`RulesScreen.kt`. وتحريرُها للمشرف صفحةُ الموقع.
struct RulesView: View {
    @EnvironmentObject private var shell: Shell
    @EnvironmentObject private var repo: Repo
    @Environment(\.palette) private var p
    @State private var blocks: [RuleBlock] = []
    @State private var updatedAt = ""
    @State private var updatedBy = ""
    @State private var loaded = false
    @State private var error = ""

    private var isAdmin: Bool { shell.isAdmin || repo.snap?.isAdmin == true }

    var body: some View {
        SubPage(
            title: "قوانين الملتقى",
            trailing: isAdmin
                ? AnyView(PillButton(label: "تحرير") { shell.goWeb("/rules") })
                : nil,
            refresh: { await load() }
        ) {
            if !loaded {
                EmptyCard(text: error.isEmpty ? "جارٍ الجلب…" : error)
            } else if blocks.isEmpty {
                EmptyCard(text: "لم تُكتب القوانين بعد.")
            } else {
                VStack(alignment: .leading, spacing: 12) {
                    ForEach(blocks) { b in block(b) }
                }
                .padding(18)
                .frame(maxWidth: .infinity, alignment: .leading)
                .card()
                if !updatedAt.isEmpty {
                    Text("آخر تحديث: \(Clock.pretty(String(updatedAt.prefix(10))))\(updatedBy.isEmpty ? "" : " — \(updatedBy)")")
                        .font(.system(size: 11)).foregroundColor(p.b400)
                        .frame(maxWidth: .infinity)
                }
            }
        }
        .task { await load() }
    }

    @ViewBuilder
    private func block(_ b: RuleBlock) -> some View {
        switch b.kind {
        case "head":
            Text(b.text).font(.system(size: 16, weight: .bold)).foregroundColor(p.b800)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.top, 4)
        case "list":
            VStack(alignment: .leading, spacing: 6) {
                ForEach(Array(b.items.enumerated()), id: \.offset) { _, item in
                    HStack(alignment: .top, spacing: 8) {
                        Circle().fill(p.gold500).frame(width: 6, height: 6).padding(.top, 8)
                        Text(item).font(.system(size: 14.5)).foregroundColor(p.b700)
                            .lineSpacing(4)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
            }
        default:
            Text(b.text).font(.system(size: 14.5)).foregroundColor(p.b700)
                .lineSpacing(5)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private func load() async {
        do {
            let o = try await Net.get("/api/rules")
            blocks = o.arr("blocks").enumerated().map { i, b in
                RuleBlock(id: i, kind: b.str("kind"), text: b.str("text"), items: b.strings("items"))
            }
            updatedAt = o.str("updated_at")
            updatedBy = o.str("updated_by")
            loaded = true
            error = ""
        } catch {
            if !loaded { self.error = Net.message(error) }
        }
    }
}
