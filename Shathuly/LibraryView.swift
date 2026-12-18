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
    /// تسجيلٌ معه نصُّه («📖 مع النصّ»)
    var hasText: Bool = false
    /// أيعدّلها هذا المشرف؟ — بحكم الخادم
    var canManage: Bool = false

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
                quranSura: it.isNull("quran_sura") ? 0 : it.int("quran_sura"),
                hasText: it.bool("has_text"), canManage: it.bool("can_manage")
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
    @State private var grouped = false
    @State private var quranOpen = false
    @State private var closed: Set<String> = []

    static let quran = "القرآن الكريم"

    private var isAdmin: Bool { shell.isAdmin || repo.snap?.isAdmin == true }

    var body: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 12) {
                HStack {
                    Text("مكتبة الملتقى").font(.display(size: 20, weight: .bold)).foregroundColor(p.b800)
                    Spacer()
                    if isAdmin {
                        PillButton(label: "إضافة مادة", primary: true) { shell.goWeb("/library") }
                    }
                }
                if let lib = repo.library {
                    filters(lib)
                    content(lib)
                } else {
                    EmptyCard(text: repo.libraryError.isEmpty ? "جارٍ الجلب…" : "\(repo.libraryError) — اسحب الشاشةَ للأسفل لتُعاد المحاولة")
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
        .onAppear { if shell.query["quran"] == "1" { quranOpen = true } }
    }

    private var plain: Bool { q.trimmingCharacters(in: .whitespaces).isEmpty && category.isEmpty && kind.isEmpty && !onlyFav }

    // MARK: التصفية — بطاقةٌ واحدة كالموقع

    private func filters(_ lib: LibraryData) -> some View {
        let cats = (lib.categories + lib.items.map(\.category)).reduce(into: [String]()) { if !$1.isEmpty && !$0.contains($1) { $0.append($1) } }
        let list = filtered(lib)
        let sections = sectionsOf(list)
        return VStack(spacing: 8) {
          InputBox(hint: "ابحث باسم الكتاب أو المؤلف...", text: $q)
          Flow(spacing: 8, lineSpacing: 8) {
            Menu {
                Button("كل التصنيفات") { category = "" }
                ForEach(cats, id: \.self) { c in Button(c) { category = c } }
            } label: { SelectBox(text: category.isEmpty ? "كل التصنيفات" : category, options: ["كل التصنيفات"] + cats) }
            Menu {
                Button("كل الأنواع") { kind = "" }
                Button("كتب PDF") { kind = "pdf" }
                Button("تسجيلات صوتية") { kind = "audio" }
                Button("روابط") { kind = "link" }
            } label: { SelectBox(text: ["pdf": "كتب PDF", "audio": "تسجيلات صوتية", "link": "روابط"][kind] ?? "كل الأنواع",
                                options: ["كل الأنواع", "كتب PDF", "تسجيلات صوتية", "روابط"]) }
            Menu {
                Button("الأحدث") { sort = "new" }
                Button("الأكثر قراءةً") { sort = "hits" }
                Button("أبجديّاً") { sort = "alpha" }
            } label: { SelectBox(text: sort == "hits" ? "الأكثر قراءةً" : sort == "alpha" ? "أبجديّاً" : "الأحدث",
                                options: ["الأحدث", "الأكثر قراءةً", "أبجديّاً"]) }
            TextToggle(label: "★ المحفوظة", on: onlyFav, onBg: Color(hex: 0xFEF3C7), onFg: Color(hex: 0xB45309)) { onlyFav.toggle() }
            if grouped && sections.count > 1 {
                TextToggle(label: closed.isEmpty ? "اطوِ الكلّ" : "افتح الكلّ") {
                    closed = closed.isEmpty ? Set(sections.map { $0.name }) : []
                }
            }
            TextToggle(label: grouped ? "قائمة واحدة" : "بالأبواب") { grouped.toggle() }
            Chip(text: "\(list.count)")
          }
        }
        .padding(12)
        .card()
    }

    // MARK: المحتوى

    @ViewBuilder
    private func content(_ lib: LibraryData) -> some View {
        let suras = lib.items.filter { $0.quranSura > 0 }.sorted { $0.quranSura < $1.quranSura }
        if !suras.isEmpty && plain { quranCard(suras) }

        /* «تابعْ ما بدأت» — تسجيلٌ سُمع في الساعات العشر الأخيرة، كالموقع */
        let since = Date().addingTimeInterval(-10 * 3600)
        let resume = plain ? Array(lib.items
            .filter { $0.kind == "audio" && $0.seconds > 30 && ($0.progressAt ?? .distantPast) >= since }
            .sorted { ($0.progressAt ?? .distantPast) > ($1.progressAt ?? .distantPast) }
            .prefix(1)) : []
        if !resume.isEmpty {
            Text("تابعْ ما بدأت").font(.display(size: 14, weight: .bold)).foregroundColor(p.b700).padding(.horizontal, 4)
            ForEach(resume.map { ("resume-" + $0.id, $0) }, id: \.0) { resumeRow($0.1) }
        }

        let list = filtered(lib)
        if list.isEmpty {
            EmptyCard(text: lib.items.isEmpty ? "المكتبة فارغة بعد." : "لا نتائج مطابقة لبحثك.")
        } else if !grouped {
            ForEach(list) { card($0) }
        } else {
            ForEach(sectionsOf(list)) { section in
                let sec = section.name
                let inSec = section.items
                Button {
                    if closed.contains(sec) { closed.remove(sec) } else { closed.insert(sec) }
                } label: {
                    HStack(spacing: 8) {
                        Text("‹").font(.app(size: 15, weight: .bold)).foregroundColor(p.b300)
                            .rotationEffect(.degrees(closed.contains(sec) ? 0 : -90))
                        Text(sec).font(.display(size: 14, weight: .bold)).foregroundColor(p.b700)
                        Chip(text: "\(inSec.count)", size: 10)
                        Spacer()
                    }
                    .padding(.horizontal, 4).padding(.vertical, 6)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                if !closed.contains(sec) {
                    ForEach(inSec) { card($0) }
                }
            }
        }
    }

    private func sectionsOf(_ list: [LibItem]) -> [LibSection] {
        var order: [String] = []
        var map: [String: [LibItem]] = [:]
        for it in list {
            let k = it.category.isEmpty ? "عام" : it.category
            if map[k] == nil { order.append(k) }
            map[k, default: []].append(it)
        }
        return order.map { LibSection(name: $0, items: map[$0] ?? []) }
    }

    private func filtered(_ lib: LibraryData) -> [LibItem] {
        var list = lib.items
        let needle = q.trimmingCharacters(in: .whitespaces)
        if needle.isEmpty && category != Self.quran { list = list.filter { $0.quranSura == 0 } }
        if !kind.isEmpty { list = list.filter { $0.kind == kind } }
        if !category.isEmpty { list = list.filter { $0.category == category } }
        if onlyFav { list = list.filter(\.favorite) }
        if !needle.isEmpty {
            list = list.filter { Arabic.contains($0.title, needle) || Arabic.contains($0.author, needle) }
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

    // MARK: القرآن الكريم — قسمٌ يُطوى، وفيه فهرسُ السور

    private func quranCard(_ suras: [LibItem]) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            Button { withAnimation(.easeOut(duration: 0.2)) { quranOpen.toggle() } } label: {
                HStack(spacing: 12) {
                    AsyncImage(url: URL(string: Site.origin + "/icons/quran.png")) { $0.resizable().scaledToFit() } placeholder: {
                        Circle().fill(p.gold500.opacity(0.2))
                    }
                    .frame(width: 48, height: 48)
                    VStack(alignment: .leading, spacing: 2) {
                        Text("القرآن الكريم").font(.display(size: 14, weight: .bold)).foregroundColor(p.b800)
                        Text("\(suras.count) سورة — بخطّ المصحف وتكبير الخطّ").font(.app(size: 11)).foregroundColor(p.b500)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    Text(quranOpen ? "طيّ ▴" : "الفهرس ▾").font(.app(size: 12, weight: .semibold)).foregroundColor(p.b500)
                }
                .padding(16)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            if quranOpen {
                if let last = suras.filter({ $0.progressAt != nil }).max(by: { ($0.progressAt ?? .distantPast) < ($1.progressAt ?? .distantPast) }) {
                    Button { open(last) } label: {
                        HStack(spacing: 12) {
                            Text("\(last.quranSura)").font(.app(size: 11, weight: .bold)).foregroundColor(p.b700)
                                .frame(width: 36, height: 36)
                                .background(RoundedRectangle(cornerRadius: 12).fill(p.gold500.opacity(0.15)))
                            VStack(alignment: .leading, spacing: 1) {
                                Text("تابعِ القراءة").font(.app(size: 11)).foregroundColor(p.b500)
                                Text(last.title).font(.app(size: 14, weight: .bold)).foregroundColor(p.b800).lineLimit(1)
                            }
                            .frame(maxWidth: .infinity, alignment: .leading)
                            Text("‹").foregroundColor(p.b300)
                        }
                        .padding(12)
                        .background(RoundedRectangle(cornerRadius: 16).fill(p.gold500.opacity(0.05)))
                        .overlay(RoundedRectangle(cornerRadius: 16).stroke(p.gold500.opacity(0.4), lineWidth: 1))
                    }
                    .buttonStyle(Pressable())
                    .padding(.horizontal, 12).padding(.bottom, 4)
                }
                Rectangle().fill(p.b50).frame(height: 1)
                LazyVGrid(columns: [GridItem(.flexible(), spacing: 6), GridItem(.flexible(), spacing: 6)], spacing: 6) {
                    ForEach(suras) { s in
                        Button { open(s) } label: {
                            HStack(spacing: 8) {
                                Text("\(s.quranSura)").font(.app(size: 10.5, weight: .bold)).foregroundColor(p.b600)
                                    .frame(width: 28, height: 28)
                                    .background(RoundedRectangle(cornerRadius: 8).fill(p.b50))
                                VStack(alignment: .leading, spacing: 0) {
                                    Text(s.title.replacingOccurrences(of: "سورة ", with: ""))
                                        .font(.app(size: 12, weight: .semibold)).foregroundColor(p.b800).lineLimit(1)
                                    if !s.description.isEmpty {
                                        Text(s.description).font(.app(size: 10)).foregroundColor(p.b400).lineLimit(1)
                                    }
                                }
                                .frame(maxWidth: .infinity, alignment: .leading)
                            }
                            .padding(.horizontal, 8).padding(.vertical, 8)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(12)
            }
        }
        .card()
    }

    // MARK: «تابعْ ما بدأت» — سطرٌ صغير

    private func resumeRow(_ item: LibItem) -> some View {
        Button { open(item) } label: {
            HStack(spacing: 12) {
                Text(item.icon).font(.app(size: 18))
                    .frame(width: 40, height: 40)
                    .background(RoundedRectangle(cornerRadius: 12).fill(p.b50))
                VStack(alignment: .leading, spacing: 1) {
                    Text(item.title).font(.app(size: 14, weight: .semibold)).foregroundColor(p.b800).lineLimit(1)
                    Text(item.whereLeft).font(.app(size: 11)).foregroundColor(p.b500)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                Text("‹").foregroundColor(p.b300)
            }
            .padding(12)
            .card()
        }
        .buttonStyle(Pressable())
    }

    // MARK: بطاقةُ المادّة — كبطاقة الموقع

    private func card(_ item: LibItem) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .top, spacing: 12) {
                if let u = absURL(item.cover) {
                    AsyncImage(url: u) { $0.resizable().scaledToFill() } placeholder: { p.b50 }
                        .frame(width: 56, height: 80)
                        .clipShape(RoundedRectangle(cornerRadius: 8))
                } else {
                    Text(item.icon).font(.app(size: 24))
                        .frame(width: 56, height: 80)
                        .background(RoundedRectangle(cornerRadius: 8).fill(p.b50))
                }
                VStack(alignment: .leading, spacing: 0) {
                    HStack(alignment: .top, spacing: 8) {
                        Text(item.title).font(.display(size: 14, weight: .bold)).foregroundColor(p.b800)
                            .fixedSize(horizontal: false, vertical: true)
                            .frame(maxWidth: .infinity, alignment: .leading)
                        Button {
                            Task { await repo.setFavorite(item.id, !item.favorite) }
                        } label: {
                            Text("★").font(.app(size: 16))
                                .foregroundColor(item.favorite ? Color(hex: 0xF59E0B) : p.b200)
                                .frame(width: 30, height: 30)
                                .tapArea(7)
                        }
                        .accessibilityLabel(item.favorite ? "أزلها من المحفوظة" : "احفظها عندك")
                    }
                    if !item.author.isEmpty {
                        Text(item.author).font(.app(size: 12)).foregroundColor(p.b500).lineLimit(1).padding(.top, 2)
                    }
                    Flow(spacing: 4, lineSpacing: 4) {
                        Chip(text: item.category.isEmpty ? "عام" : item.category)
                        Text(item.kindLabel)
                            .font(.app(size: 11, weight: .semibold)).foregroundColor(p.b600)
                            .padding(.horizontal, 8).padding(.vertical, 3)
                            .background(Capsule().fill(p.b100))
                        if item.hasText {
                            Text("📖 مع النصّ")
                                .font(.app(size: 11, weight: .semibold)).foregroundColor(p.gold600)
                                .padding(.horizontal, 8).padding(.vertical, 3)
                                .background(Capsule().fill(p.gold500.opacity(0.15)))
                        }
                        if !item.prettySize.isEmpty { Chip(text: item.prettySize) }
                        if !item.whereLeft.isEmpty {
                            Text(item.whereLeft)
                                .font(.app(size: 11, weight: .semibold)).foregroundColor(p.b700)
                                .padding(.horizontal, 8).padding(.vertical, 3)
                                .background(Capsule().fill(p.b100))
                        }
                    }
                    .padding(.top, 6)
                }
            }
            if !item.description.isEmpty {
                Text(item.description).font(.app(size: 12)).foregroundColor(p.b600)
                    .lineLimit(3).lineSpacing(3)
                    .padding(.top, 12)
            }
            HStack(spacing: 8) {
                Button { open(item) } label: {
                    Text(item.openLabel).font(.app(size: 12.5, weight: .bold)).foregroundColor(.white)
                        .padding(.horizontal, 16).padding(.vertical, 8)
                        .background(RoundedRectangle(cornerRadius: 12).fill(p.primary))
                }
                .buttonStyle(Pressable())
                Text("تم الفتح \(item.hits)" + (item.createdAt.map { " · " + Clock.ago($0) } ?? ""))
                    .font(.app(size: 11)).foregroundColor(p.b400)
                Spacer(minLength: 0)
                if item.canManage {
                    Button("تعديل") { shell.goWeb("/library") }
                        .font(.app(size: 12, weight: .semibold)).foregroundColor(p.b600)
                }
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
        shell.go("/library/\(item.id)")
    }
}

/// بابٌ من أبواب المكتبة في العرض «بالأبواب».
struct LibSection: Identifiable {
    let name: String
    let items: [LibItem]
    var id: String { name }
}
