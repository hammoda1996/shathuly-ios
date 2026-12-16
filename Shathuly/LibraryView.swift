import SwiftUI
import UIKit

// MARK: - النموذج (`/api/app/v1/library`) — كـ`LibraryData` في أندرويد

struct LibItem: Identifiable, Hashable {
    let id: String
    let title: String
    let author: String
    let category: String
    let description: String
    let kind: String
    let linkUrl: String
    let fileUrl: String
    let cover: String
    let size: Int64
    let hits: Int
    let createdAt: Date?
    var favorite: Bool
    let page: Int
    let seconds: Int
    let progressAt: Date?
    let quranSura: Int

    var icon: String {
        switch kind {
        case "audio": return "🎧"
        case "link": return "🔗"
        case "text": return "📖"
        default: return "📕"
        }
    }

    var kindLabel: String {
        switch kind {
        case "audio": return "تسجيل صوتي"
        case "link": return "رابط خارجي"
        case "text": return "نصّ"
        default: return "كتاب PDF"
        }
    }

    var openLabel: String {
        switch kind {
        case "audio": return "استماع"
        case "link": return "فتح الرابط"
        default: return "قراءة"
        }
    }

    var prettySize: String {
        if size <= 0 { return "" }
        if kind == "text" { return "\(max(1, Int((Double(size) / 5 / 200).rounded()))) دقيقة قراءة" }
        let mb = Double(size) / 1_048_576
        if mb >= 1 { return String(format: "%.1f م.ب", mb) }
        return "\(max(1, Int(size / 1024))) ك.ب"
    }

    var whereLeft: String {
        if kind == "audio" && seconds > 0 {
            let m = seconds / 60, s = seconds % 60
            return "عند الدقيقة \(m):\(s < 10 ? "0\(s)" : "\(s)")"
        }
        if page > 0 { return "عند صفحة \(page)" }
        return ""
    }

    /// بدأها ولم يكد — كـ`started` في أندرويد.
    var started: Bool { progressAt != nil && (page > 1 || seconds > 30) }
}

struct LibraryData {
    let categories: [String]
    var items: [LibItem]

    static func parse(_ o: JSON) -> LibraryData {
        let cats = ((o["categories"] as? [Any]) ?? []).compactMap { $0 as? String }
        let items = o.arr("items").map { it in
            LibItem(
                id: it.str("id"), title: it.str("title"), author: it.str("author"),
                category: it.str("category"), description: it.str("description"),
                kind: it.str("kind").isEmpty ? "pdf" : it.str("kind"),
                linkUrl: it.str("link_url"), fileUrl: it.str("file_url"), cover: it.str("cover_url"),
                size: Int64((it["size_bytes"] as? NSNumber)?.int64Value ?? 0), hits: it.int("hits"),
                createdAt: Clock.parse(it.str("created_at")), favorite: it.bool("favorite"),
                page: it.int("progress_page"), seconds: it.int("progress_seconds"),
                progressAt: Clock.parse(it.str("progress_at")),
                quranSura: it.isNull("quran_sura") ? 0 : it.int("quran_sura")
            )
        }
        return LibraryData(categories: cats, items: items)
    }
}

// MARK: - الشاشة

/// المكتبةُ أصليّةً — كـ`LibraryScreen.kt`: بحثٌ، وتصفيةٌ بالباب والنوع، والمحفوظة، وترتيبٌ؛
/// و«تابعْ ما بدأت»، والقرآنُ الكريمُ سوراً، والموادُّ أبواباً تُطوى. والقارئُ والمشغّلُ صفحةُ الموقع.
struct LibraryView: View {
    @EnvironmentObject private var repo: Repo
    @EnvironmentObject private var shell: Shell
    @Environment(\.palette) private var p
    @State private var q = ""
    @State private var category = ""
    @State private var kind = ""
    @State private var sort = "new"
    @State private var onlyFav = false
    @State private var closed: Set<String> = []

    static let quran = "القرآن الكريم"

    var body: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 8) {
                Text("المكتبة").font(.system(size: 21, weight: .bold)).foregroundColor(p.b800)
                search
                filters
                if let lib = repo.library, !lib.items.isEmpty {
                    content(lib)
                } else {
                    EmptyCard(text: repo.library == nil
                              ? (repo.libraryError.isEmpty ? "جارٍ الجلب…" : "\(repo.libraryError) — اسحب الشاشةَ للأسفل لتُعاد المحاولة")
                              : "لا توجد موادُّ في المكتبة بعد.")
                }
                StatusLine().padding(.top, 8)
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 16)
            .frame(maxWidth: 720)
            .frame(maxWidth: .infinity)
        }
        .scrollDismissesKeyboard(.interactively)
        .background(p.bg.ignoresSafeArea())
        .refreshable { await repo.refreshLibrary() }
        .task { await repo.refreshLibraryIfStale() }
    }

    private var plain: Bool { q.isEmpty && category.isEmpty && kind.isEmpty && !onlyFav }

    @ViewBuilder
    private func content(_ lib: LibraryData) -> some View {
        let suras = lib.items.filter { $0.quranSura > 0 }.sorted { $0.quranSura < $1.quranSura }
        if !suras.isEmpty && plain { quranCard(suras) }

        let resume = lib.items.filter { $0.started && $0.quranSura == 0 }
            .sorted { ($0.progressAt ?? .distantPast) > ($1.progressAt ?? .distantPast) }
            .prefix(3)
        if !resume.isEmpty && plain {
            Text("تابعْ ما بدأت").font(.system(size: 14, weight: .bold)).foregroundColor(p.b700).padding(.top, 6)
            /* معرّفٌ مستقلٌّ في «تابعْ ما بدأت» — فالمادّةُ نفسُها في بابها أيضاً، وتكرارُ المعرّف يُخفيها هناك */
            ForEach(resume.map { ("resume-" + $0.id, $0) }, id: \.0) { card($0.1) }
        }

        let list = filtered(lib)
        if list.isEmpty {
            EmptyCard(text: "لا شيءَ يوافق بحثك.")
        } else if !plain || sort != "new" {
            ForEach(list) { card($0) }
        } else {
            let cats = (lib.categories + list.map(\.category)).reduce(into: [String]()) { if !$0.contains($1) { $0.append($1) } }
            ForEach(cats, id: \.self) { cat in
                let inCat = list.filter { $0.category == cat }
                if !inCat.isEmpty {
                    Button {
                        if closed.contains(cat) { closed.remove(cat) } else { closed.insert(cat) }
                    } label: {
                        HStack {
                            Image(systemName: closed.contains(cat) ? "chevron.left" : "chevron.down")
                                .font(.system(size: 11, weight: .bold)).foregroundColor(p.b400)
                            Text(cat.isEmpty ? "عام" : cat).font(.system(size: 15, weight: .bold)).foregroundColor(p.b700)
                            Spacer()
                            Chip(text: "\(inCat.count)", color: p.b500)
                        }
                        .padding(.horizontal, 4).padding(.top, 10).padding(.bottom, 2)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    if !closed.contains(cat) {
                        ForEach(inCat) { card($0) }
                    }
                }
            }
        }
    }

    // MARK: البحث والمرشّحات

    private var search: some View {
        HStack(spacing: 8) {
            Image(systemName: "magnifyingglass").foregroundColor(p.b400)
            TextField("ابحث في العنوان والمؤلّف والوصف", text: $q).font(.system(size: 14)).submitLabel(.search)
            if !q.isEmpty {
                Button { q = "" } label: { Image(systemName: "xmark.circle.fill").foregroundColor(p.b300) }
            }
        }
        .padding(.horizontal, 12).padding(.vertical, 10)
        .background(RoundedRectangle(cornerRadius: 14).fill(p.surface))
        .overlay(RoundedRectangle(cornerRadius: 14).stroke(p.b100, lineWidth: 1))
    }

    private var filters: some View {
        let cats = repo.library.map { lib in
            (lib.categories + lib.items.map(\.category)).reduce(into: [String]()) { if !$1.isEmpty && !$0.contains($1) { $0.append($1) } }
        } ?? []
        return ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 6) {
                Menu {
                    Button("كلّ الأبواب") { category = "" }
                    ForEach(cats, id: \.self) { c in Button(c) { category = c } }
                } label: { FilterChip(label: category.isEmpty ? "الباب" : category, on: !category.isEmpty) }
                Menu {
                    Button("كلّ الأنواع") { kind = "" }
                    Button("كتب PDF") { kind = "pdf" }
                    Button("تسجيلات صوتيّة") { kind = "audio" }
                    Button("نصوص") { kind = "text" }
                    Button("روابط") { kind = "link" }
                } label: {
                    FilterChip(label: ["pdf": "كتب", "audio": "تسجيلات", "text": "نصوص", "link": "روابط"][kind] ?? "النوع", on: !kind.isEmpty)
                }
                Button { onlyFav.toggle() } label: {
                    FilterChip(label: "★ المحفوظة", on: onlyFav, icon: onlyFav ? "checkmark" : "")
                }
                Menu {
                    Button("الأحدث") { sort = "new" }
                    Button("الأكثر فتحاً") { sort = "hits" }
                    Button("أبجديّاً") { sort = "alpha" }
                } label: {
                    FilterChip(label: sort == "hits" ? "الأكثر فتحاً" : sort == "alpha" ? "أبجديّاً" : "الأحدث", on: false, icon: "arrow.up.arrow.down")
                }
                if !plain {
                    Button("مسحُ التصفية") { q = ""; category = ""; kind = ""; onlyFav = false }
                        .font(.system(size: 12, weight: .semibold)).foregroundColor(p.errFg).padding(.horizontal, 6)
                }
            }
        }
    }

    private func filtered(_ lib: LibraryData) -> [LibItem] {
        var list = lib.items
        if q.isEmpty && category != Self.quran { list = list.filter { $0.quranSura == 0 } }
        if !kind.isEmpty { list = list.filter { $0.kind == kind } }
        if !category.isEmpty { list = list.filter { $0.category == category } }
        if onlyFav { list = list.filter(\.favorite) }
        let needle = q.trimmingCharacters(in: .whitespaces)
        if !needle.isEmpty {
            list = list.filter { Arabic.contains($0.title, needle) || Arabic.contains($0.author, needle) || Arabic.contains($0.description, needle) }
        }
        switch sort {
        case "hits": list.sort { $0.hits > $1.hits }
        case "alpha": list.sort { Arabic.normalize($0.title) < Arabic.normalize($1.title) }
        default:
            list.sort { ($0.createdAt ?? .distantPast) > ($1.createdAt ?? .distantPast) }
            if category == Self.quran { list.sort { ($0.quranSura > 0 ? $0.quranSura : 1000) < ($1.quranSura > 0 ? $1.quranSura : 1000) } }
        }
        return list
    }

    // MARK: القرآن الكريم

    private func quranCard(_ suras: [LibItem]) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("القرآن الكريم").font(.system(size: 16, weight: .bold)).foregroundColor(p.b800)
                Spacer()
                Button("كلّ السور") { category = Self.quran }
                    .font(.system(size: 12, weight: .semibold)).foregroundColor(p.b600)
            }
            if let last = suras.filter({ $0.progressAt != nil }).max(by: { ($0.progressAt ?? .distantPast) < ($1.progressAt ?? .distantPast) }) {
                Button { open(last) } label: {
                    HStack {
                        Text("تابع القراءة: \(last.title)").font(.system(size: 13, weight: .semibold)).foregroundColor(.white)
                        Spacer()
                        Image(systemName: "chevron.left").foregroundColor(.white.opacity(0.8))
                    }
                    .padding(.horizontal, 14).padding(.vertical, 11)
                    .background(RoundedRectangle(cornerRadius: 12).fill(p.primary))
                }
                .buttonStyle(Pressable())
            }
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 6) {
                    ForEach(suras.prefix(30)) { s in
                        Button { open(s) } label: {
                            VStack(spacing: 2) {
                                Text("\(s.quranSura)").font(.system(size: 10)).foregroundColor(p.b400)
                                Text(s.title.replacingOccurrences(of: "سورة ", with: ""))
                                    .font(.system(size: 13, weight: .bold)).foregroundColor(p.b700).lineLimit(1)
                            }
                            .padding(.horizontal, 12).padding(.vertical, 8)
                            .background(RoundedRectangle(cornerRadius: 12).fill(p.b50))
                        }
                        .buttonStyle(Pressable())
                    }
                }
            }
        }
        .padding(16)
        .card(edge: p.gold500.opacity(0.4))
    }

    // MARK: بطاقةُ المادّة

    private func card(_ item: LibItem) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .top, spacing: 12) {
                if let u = absURL(item.cover) {
                    AsyncImage(url: u) { $0.resizable().scaledToFill() } placeholder: { p.b50 }
                        .frame(width: 52, height: 70)
                        .clipShape(RoundedRectangle(cornerRadius: 8))
                } else {
                    Text(item.icon).font(.system(size: 22))
                        .frame(width: 52, height: 52)
                        .background(RoundedRectangle(cornerRadius: 12).fill(p.b50))
                }
                VStack(alignment: .leading, spacing: 3) {
                    Text(item.title).font(.system(size: 14, weight: .bold)).foregroundColor(p.b800).lineLimit(3)
                    if !item.author.isEmpty {
                        Text(item.author).font(.system(size: 12)).foregroundColor(p.b500).lineLimit(1)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                Button {
                    Task { await repo.setFavorite(item.id, !item.favorite) }
                } label: {
                    Text("★").font(.system(size: 18, weight: .bold))
                        .foregroundColor(item.favorite ? Color(hex: 0xF59E0B) : p.b200)
                        .frame(width: 36, height: 36)
                }
                .accessibilityLabel(item.favorite ? "أزلها من المحفوظة" : "احفظها عندك")
            }
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 4) {
                    Chip(text: item.category.isEmpty ? "عام" : item.category)
                    Chip(text: item.kindLabel)
                    if !item.prettySize.isEmpty { Chip(text: item.prettySize) }
                    if !item.whereLeft.isEmpty { Chip(text: item.whereLeft, color: p.gold600) }
                }
            }
            .padding(.top, 10)
            if !item.description.isEmpty {
                Text(item.description).font(.system(size: 12)).foregroundColor(p.b600).lineLimit(3).padding(.top, 8)
            }
            HStack {
                Button { open(item) } label: {
                    Text(item.openLabel).font(.system(size: 12, weight: .bold)).foregroundColor(.white)
                        .padding(.horizontal, 16).padding(.vertical, 8)
                        .background(Capsule().fill(p.primary))
                }
                .buttonStyle(Pressable())
                Spacer()
                Text("فُتح \(item.hits)" + (item.createdAt.map { " · " + Clock.ago($0) } ?? ""))
                    .font(.system(size: 11)).foregroundColor(p.b400)
            }
            .padding(.top, 12)
        }
        .padding(16)
        .card()
    }

    private func open(_ item: LibItem) {
        if item.kind == "link" {
            if let u = URL(string: item.linkUrl), u.scheme?.hasPrefix("http") == true { UIApplication.shared.open(u) }
            return
        }
        /* القارئُ والمشغّلُ في صفحة الموقع — بموضع القراءة المحفوظ */
        shell.go("/library/\(item.id)")
    }
}
