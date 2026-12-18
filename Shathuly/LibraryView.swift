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

/// صفحاتُ المكتبة — كعناوين الموقع: `?shelf=` و`?series=` و`?quran=1`.
enum LibPage: Equatable {
    case main, shelf(String), series(String), quran
}

/// المكتبةُ بتصميمها الجديد — كصفحة الموقع (2.124): الرئيسةُ بحثٌ وأقسامٌ و«تابِع ما بدأت»
/// وبطاقةُ القرآن ورفوفٌ أفقيّة، وصفحةُ الرفّ بطاقاتٌ هادئةٌ وأدواتُها في «⋯»، وصفحةُ السلسلة
/// حلقاتُها، وصفحةُ القرآن «ختمتي» وفهرسُ السور. والقارئُ والمشغّلُ شاشةُ المادّة.
struct LibraryView: View {
    @EnvironmentObject private var repo: Repo
    @EnvironmentObject private var shell: Shell
    @Environment(\.palette) private var p
    @State private var q = ""
    @State private var sort = "new"
    @State private var page: LibPage = LibraryView.remembered
    @State private var khatma: Khatma?
    @State private var removing: LibItem?
    @State private var failure = ""

    /// الصفحةُ تبقى بين الانتقالات: فالرجوعُ من مادّةٍ يعود إلى رفّها لا إلى رئيسة المكتبة.
    static var remembered: LibPage = .main

    struct Khatma { let sura: Int; let progress: Double; let completed: Int }

    private var isAdmin: Bool { shell.isAdmin || repo.snap?.isAdmin == true }
    private let deep = Color(hex: 0x25523E)

    var body: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 16) {
                if !failure.isEmpty {
                    Text(failure).font(.app(size: 13, weight: .semibold)).foregroundColor(p.errFg)
                        .padding(12).frame(maxWidth: .infinity, alignment: .leading)
                        .background(RoundedRectangle(cornerRadius: 12).fill(p.errBg))
                        .onTapGesture { failure = "" }
                }
                if let lib = repo.library {
                    switch page {
                    case .main: mainPage(lib)
                    case .shelf(let id): shelfPage(lib, id)
                    case .series(let id): seriesPage(lib, id)
                    case .quran: quranPage(lib)
                    }
                } else {
                    header
                    EmptyCard(text: repo.libraryError.isEmpty ? "جارٍ الجلب…" : "\(repo.libraryError) — اسحب الشاشةَ للأسفل لتُعاد المحاولة")
                }
                StatusLine().padding(.top, 8)
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 16)
            .frame(maxWidth: 720)
            .frame(maxWidth: .infinity)
        }
        .id(pageKey)
        .scrollDismissesKeyboard(.interactively)
        .background(p.bg.ignoresSafeArea())
        .refreshable { await repo.refreshLibrary(); await loadKhatma() }
        .task { await repo.refreshLibraryIfStale() }
        .task { await loadKhatma() }
        .onAppear { applyQuery() }
        .onChange(of: shell.query) { _ in applyQuery() }
        .onChange(of: shell.libraryHome) { _ in page = .main }
        .onChange(of: page) { new in
            LibraryView.remembered = new
            q = ""
        }
        .confirmationDialog(removing.map { "حذف «\($0.title)» (\(LibGroup.label($0.kind))) من المكتبة نهائياً؟" } ?? "",
                            isPresented: Binding(get: { removing != nil }, set: { if !$0 { removing = nil } }),
                            titleVisibility: .visible) {
            Button("نعم، احذف", role: .destructive) {
                if let it = removing { Task { await remove(it) } }
            }
            Button("إلغاء", role: .cancel) {}
        }
    }

    /// كلُّ صفحةٍ تبدأ من أعلاها.
    private var pageKey: String {
        switch page {
        case .main: return "main"
        case .shelf(let s): return "shelf-" + s
        case .series(let s): return "series-" + s
        case .quran: return "quran"
        }
    }

    /// عنوانٌ جاء من صفحةٍ أخرى (`/library?quran=1` من «الفهرس»، و`?series=` من الحلقة).
    private func applyQuery() {
        let qy = shell.query
        if qy["quran"] == "1" { page = .quran }
        else if let s = qy["series"], !s.isEmpty { page = .series(s) }
        else if let s = qy["shelf"], !s.isEmpty { page = .shelf(s) }
        else { return }
        shell.clearQuery()
    }

    private func loadKhatma() async {
        if Demo.on { return }
        guard let o = try? await Net.get("/api/me/khatma"), let k = o.obj("khatma") else { return }
        khatma = Khatma(sura: k.int("sura"), progress: (k["progress"] as? NSNumber)?.doubleValue ?? 0,
                        completed: k.int("completed"))
    }

    private func remove(_ it: LibItem) async {
        do {
            _ = try await Net.send("DELETE", "/api/library/\(it.id)")
            await repo.refreshLibrary()
        } catch {
            failure = Net.message(error)
        }
    }

    // MARK: الأجزاء المشتركة

    private var header: some View {
        HStack(alignment: .bottom) {
            VStack(alignment: .leading, spacing: 2) {
                Text("مكتبة الملتقى").font(.display(size: 20, weight: .bold)).foregroundColor(p.b800)
                if let n = repo.library?.items.count {
                    Text("\(LibGroup.num(n)) مادّة — قرآنٌ وأورادٌ ودروسٌ وكتبٌ وإنشاد")
                        .font(.app(size: 12)).foregroundColor(p.b600)
                }
            }
            Spacer()
            if isAdmin {
                PillButton(label: "+ إضافة مادّة", primary: true) { shell.goWeb("/library") }
            }
        }
    }

    private var backButton: some View {
        Button { page = .main } label: {
            Text("← المكتبة").font(.app(size: 14, weight: .bold)).foregroundColor(p.primary)
                .frame(minHeight: 44)
        }
        .buttonStyle(Pressable())
    }

    private func searchRow(_ hint: String) -> some View {
        HStack(spacing: 8) {
            HStack(spacing: 8) {
                Image(systemName: "magnifyingglass").foregroundColor(p.b500)
                TextField(hint, text: $q)
                    .font(.app(size: 15))
                    .submitLabel(.search)
            }
            .padding(.horizontal, 14)
            .frame(height: 46)
            .background(RoundedRectangle(cornerRadius: 14).fill(p.surface))
            .overlay(RoundedRectangle(cornerRadius: 14).stroke(p.b200, lineWidth: 1))
            Menu {
                Picker("الترتيب", selection: $sort) {
                    Text("الأحدث").tag("new")
                    Text("الأكثر فتحاً").tag("hits")
                    Text("أبجديّاً").tag("alpha")
                }
            } label: {
                Text((["hits": "الأكثر فتحاً", "alpha": "أبجديّاً"][sort] ?? "الأحدث") + " ▾")
                    .font(.app(size: 13, weight: .bold)).foregroundColor(p.b700)
                    .padding(.horizontal, 12)
                    .frame(height: 46)
                    .background(RoundedRectangle(cornerRadius: 14).fill(p.surface))
                    .overlay(RoundedRectangle(cornerRadius: 14).stroke(p.b200, lineWidth: 1))
            }
            .accessibilityLabel("الترتيب")
        }
    }

    private func chips(_ lib: LibraryData, shelves: [LibShelf: [LibEntry]], favs: Int) -> some View {
        var list = [ChipItem(id: "all", label: "الكلّ", target: .main, on: page == .main)]
        for s in LibShelf.allCases where !(shelves[s]?.isEmpty ?? true) {
            list.append(ChipItem(id: s.rawValue, label: "\(s.chip) \(LibGroup.num(shelves[s]?.count ?? 0))",
                                 target: .shelf(s.rawValue), on: page == .shelf(s.rawValue)))
        }
        let suras = lib.items.filter { $0.quranSura > 0 }.count
        if suras > 0 { list.append(ChipItem(id: "quran", label: "القرآن \(LibGroup.num(suras))", target: .quran, on: false)) }
        list.append(ChipItem(id: "fav", label: "★ المحفوظة" + (favs > 0 ? " \(LibGroup.num(favs))" : ""),
                             target: .shelf("fav"), on: page == .shelf("fav")))
        return ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(list) { c in
                    Button { page = c.target } label: {
                        Text(c.label).font(.app(size: 14, weight: .bold))
                            .foregroundColor(c.on ? .white : p.b700)
                            .padding(.horizontal, 14)
                            .frame(height: 40)
                            .background(Capsule().fill(c.on ? p.primary : p.surface))
                            .overlay(Capsule().stroke(c.on ? p.primary : p.b200, lineWidth: 1))
                    }
                    .buttonStyle(Pressable())
                    .accessibilityAddTraits(c.on ? .isSelected : [])
                }
            }
            .padding(.horizontal, 16)
        }
        .padding(.horizontal, -16)
    }

    struct ChipItem: Identifiable { let id: String; let label: String; let target: LibPage; let on: Bool }

    private func shelved(_ entries: [LibEntry]) -> [LibShelf: [LibEntry]] {
        var m: [LibShelf: [LibEntry]] = [:]
        for e in LibGroup.sorted(entries, by: sort) { m[LibGroup.shelf(e), default: []].append(e) }
        return m
    }

    private func sectionTitle(_ t: String) -> some View {
        Text(t).font(.display(size: 15, weight: .bold)).foregroundColor(p.b700)
    }

    // MARK: الرئيسة

    @ViewBuilder
    private func mainPage(_ lib: LibraryData) -> some View {
        let entries = LibGroup.entries(lib.items)
        let shelves = shelved(entries)
        let term = q.trimmingCharacters(in: .whitespaces)
        header
        searchRow("ابحث بالعنوان أو المؤلّف…")
        chips(lib, shelves: shelves, favs: entries.filter(\.favorite).count)

        if !term.isEmpty {
            let suras = lib.items.filter { $0.quranSura > 0 && Arabic.contains($0.title, term) }.sorted { $0.quranSura < $1.quranSura }
            results(LibGroup.sorted(entries, by: sort).filter { LibGroup.matches($0, term) }, suras: suras, empty: "لا نتائج مطابقة لبحثك.")
        } else if lib.items.isEmpty {
            EmptyCard(text: "المكتبة فارغة بعد.")
        } else {
            resume(lib)
            quranCard(lib)
            ForEach(LibShelf.allCases) { s in
                if let list = shelves[s], !list.isEmpty { shelfRow(s, list) }
            }
        }
    }

    /// «تابِع ما بدأت» — تسجيلاتٌ سُمعت في الساعات العشر الأخيرة (بطلب صاحب الملتقى)، ثلاثةٌ في الأكثر.
    @ViewBuilder
    private func resume(_ lib: LibraryData) -> some View {
        let since = Date().addingTimeInterval(-10 * 3600)
        let list = Array(lib.items
            .filter { $0.kind == "audio" && $0.seconds > 30 && ($0.progressAt ?? .distantPast) >= since }
            .sorted { ($0.progressAt ?? .distantPast) > ($1.progressAt ?? .distantPast) }
            .prefix(3))
        if !list.isEmpty {
            VStack(alignment: .leading, spacing: 10) {
                sectionTitle("تابِع ما بدأت")
                VStack(spacing: 0) {
                    ForEach(Array(list.enumerated()), id: \.1.id) { i, it in
                        if i > 0 { Rectangle().fill(p.b100).frame(height: 1) }
                        Button { open(it) } label: {
                            HStack(spacing: 12) {
                                Image(systemName: "waveform").foregroundColor(p.primary)
                                    .frame(width: 44, height: 44)
                                    .background(RoundedRectangle(cornerRadius: 12).fill(p.b50))
                                VStack(alignment: .leading, spacing: 3) {
                                    Text(it.title).font(.app(size: 15, weight: .bold)).foregroundColor(p.b800).lineLimit(1)
                                    Text("استماع · " + it.whereLeft).font(.app(size: 12)).foregroundColor(p.b600)
                                }
                                .frame(maxWidth: .infinity, alignment: .leading)
                                Text("تابِع").font(.app(size: 13, weight: .bold)).foregroundColor(.white)
                                    .padding(.horizontal, 12).frame(height: 36)
                                    .background(RoundedRectangle(cornerRadius: 10).fill(p.primary))
                            }
                            .padding(.horizontal, 14).padding(.vertical, 12)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                    }
                }
                .card()
            }
        }
    }

    /// بطاقةُ القرآن الكريم — بابُه وحدَه، وفيها موضعُ «ختمتي».
    @ViewBuilder
    private func quranCard(_ lib: LibraryData) -> some View {
        let suras = lib.items.filter { $0.quranSura > 0 }
        if !suras.isEmpty {
            Button { page = .quran } label: {
                HStack(spacing: 14) {
                    quranIcon(52)
                    VStack(alignment: .leading, spacing: 2) {
                        Text("القرآن الكريم").font(.display(size: 17, weight: .bold)).foregroundColor(.white)
                        Text(quranLine(suras)).font(.app(size: 13)).foregroundColor(.white.opacity(0.85))
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    Text("‹").font(.app(size: 20)).foregroundColor(.white.opacity(0.8))
                }
                .padding(16)
                .background(RoundedRectangle(cornerRadius: 16).fill(deep))
            }
            .buttonStyle(Pressable())
        }
    }

    private func quranLine(_ suras: [LibItem]) -> String {
        let n = "\(LibGroup.num(suras.count)) سورة"
        if let k = khatma, let s = suras.first(where: { $0.quranSura == k.sura }) {
            return n + " · ختمتي عند \(s.title) \(LibGroup.num(Int((k.progress * 100).rounded())))٪"
        }
        return n + " · بخطّ المصحف وتكبير الخطّ"
    }

    private func quranIcon(_ side: CGFloat) -> some View {
        AsyncImage(url: URL(string: Site.origin + "/icons/quran.png")) { $0.resizable().scaledToFit() } placeholder: {
            Circle().fill(p.gold500.opacity(0.2))
        }
        .frame(width: side, height: side)
        .accessibilityHidden(true)
    }

    /// رفٌّ في الرئيسة: عنوانُه و«عرض الكلّ»، وبطاقاتٌ تمرّ أفقيّاً (والإنشادُ سطورٌ).
    private func shelfRow(_ s: LibShelf, _ list: [LibEntry]) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .firstTextBaseline) {
                sectionTitle(s.title)
                Spacer()
                Button { page = .shelf(s.rawValue) } label: {
                    Text("عرض الكلّ (\(LibGroup.num(list.count))) ‹").font(.app(size: 13, weight: .bold)).foregroundColor(p.primary)
                        .frame(minHeight: 32)
                }
                .buttonStyle(Pressable())
            }
            if s == .inshad {
                VStack(spacing: 0) {
                    ForEach(Array(list.prefix(5).enumerated()), id: \.1.id) { i, e in
                        if i > 0 { Rectangle().fill(p.b100).frame(height: 1) }
                        inshadRow(e)
                    }
                }
                .card()
            } else {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(alignment: .top, spacing: 10) {
                        ForEach(list.prefix(12)) { e in
                            switch s {
                            case .books: bookTile(e)
                            case .lessons: lessonTile(e)
                            default: workTile(e)
                            }
                        }
                    }
                    .padding(.horizontal, 16)
                    .padding(.vertical, 2)
                }
                .padding(.horizontal, -16)
            }
        }
    }

    private func icon(_ e: LibEntry) -> String {
        if e.type == .series || e.lead.kind == "audio" { return "waveform" }
        if e.lead.kind == "link" { return "link" }
        return "book"
    }

    private func workTile(_ e: LibEntry) -> some View {
        Button { open(e) } label: {
            VStack(alignment: .leading, spacing: 0) {
                Image(systemName: icon(e)).font(.app(size: 26)).foregroundColor(p.primary)
                    .frame(maxWidth: .infinity).frame(height: 84)
                    .background(p.b50)
                VStack(alignment: .leading, spacing: 6) {
                    Text(e.title).font(.display(size: 13, weight: .bold)).foregroundColor(p.b800)
                        .lineLimit(2).multilineTextAlignment(.leading)
                        .fixedSize(horizontal: false, vertical: true)
                    Spacer(minLength: 0)
                    Text(LibGroup.formatsLine(e)).font(.app(size: 12)).foregroundColor(p.b600).lineLimit(1)
                }
                .padding(10)
                .frame(height: 84, alignment: .topLeading)
            }
            .frame(width: 150)
            .background(p.surface)
            .clipShape(RoundedRectangle(cornerRadius: 16))
            .overlay(RoundedRectangle(cornerRadius: 16).stroke(p.b100, lineWidth: 1))
        }
        .buttonStyle(Pressable())
    }

    private func lessonTile(_ e: LibEntry) -> some View {
        let series = e.type == .series
        let fresh = series && LibGroup.fresh(e.latest)
        let badge = series ? (fresh ? "جديد" : LibGroup.episodes(e.items.count)) : (e.lead.kind == "audio" ? "تسجيل" : LibGroup.label(e.lead.kind))
        let meta = series ? "\(LibGroup.episodes(e.items.count)) · آخرها \(LibGroup.dayMonth(e.latest))" : (e.author.isEmpty ? LibGroup.formatsLine(e) : e.author)
        return Button { open(e) } label: {
            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    Image(systemName: icon(e)).foregroundColor(.white)
                        .frame(width: 40, height: 40)
                        .background(RoundedRectangle(cornerRadius: 12).fill(deep))
                    Spacer()
                    Text(badge).font(.app(size: 12, weight: .bold))
                        .foregroundColor(fresh ? p.gold600 : p.b700)
                        .padding(.horizontal, 8).padding(.vertical, 3)
                        .background(RoundedRectangle(cornerRadius: 10).fill(fresh ? p.gold500.opacity(0.15) : p.b50))
                }
                Text(e.title).font(.display(size: 14, weight: .bold)).foregroundColor(p.b800)
                    .lineLimit(2).multilineTextAlignment(.leading)
                    .fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 0)
                Text(meta).font(.app(size: 12)).foregroundColor(p.b600).lineLimit(1)
            }
            .padding(14)
            .frame(width: 220, height: 150, alignment: .topLeading)
            .background(RoundedRectangle(cornerRadius: 16).fill(p.surface))
            .overlay(RoundedRectangle(cornerRadius: 16).stroke(p.b100, lineWidth: 1))
        }
        .buttonStyle(Pressable())
    }

    private func bookTile(_ e: LibEntry) -> some View {
        let cover = e.items.first { !$0.cover.isEmpty }.flatMap { absURL($0.cover) }
        return Button { open(e) } label: {
            VStack(alignment: .leading, spacing: 6) {
                Group {
                    if let cover {
                        AsyncImage(url: cover) { $0.resizable().scaledToFill() } placeholder: { p.sand100 }
                    } else {
                        Text(e.title).font(.display(size: 12, weight: .bold)).foregroundColor(p.b800)
                            .lineLimit(4).multilineTextAlignment(.leading)
                            .padding(10)
                            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomLeading)
                            .background(p.sand100)
                    }
                }
                .frame(width: 112, height: 150)
                .clipShape(RoundedRectangle(cornerRadius: 10))
                .overlay(RoundedRectangle(cornerRadius: 10).stroke(p.sand300.opacity(0.5), lineWidth: 1))
                if cover != nil {
                    Text(e.title).font(.app(size: 13, weight: .bold)).foregroundColor(p.b800).lineLimit(2)
                }
                Text(e.author.isEmpty ? LibGroup.formatsLine(e) : e.author).font(.app(size: 12)).foregroundColor(p.b600).lineLimit(1)
            }
            .frame(width: 112, alignment: .leading)
        }
        .buttonStyle(Pressable())
    }

    private func inshadRow(_ e: LibEntry) -> some View {
        Button { open(e) } label: {
            HStack(spacing: 12) {
                Image(systemName: e.lead.kind == "link" ? "link" : "play.fill").font(.app(size: 14)).foregroundColor(p.primary)
                    .frame(width: 40, height: 40)
                    .background(Circle().fill(p.b50))
                VStack(alignment: .leading, spacing: 2) {
                    Text(e.title).font(.app(size: 15, weight: .bold)).foregroundColor(p.b800).lineLimit(1)
                    Text([e.author, LibGroup.formatsLine(e)].filter { !$0.isEmpty }.joined(separator: " · "))
                        .font(.app(size: 12)).foregroundColor(p.b600).lineLimit(1)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .padding(.horizontal, 14).padding(.vertical, 10)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    // MARK: صفحةُ الرفّ ونتائجُ البحث

    @ViewBuilder
    private func shelfPage(_ lib: LibraryData, _ id: String) -> some View {
        let entries = LibGroup.entries(lib.items)
        let shelves = shelved(entries)
        let favs = LibGroup.sorted(entries.filter(\.favorite), by: sort)
        let shelf = LibShelf(rawValue: id)
        let title = id == "fav" ? "المحفوظة" : shelf?.title ?? ""
        let note = id == "fav" ? "ما حفظتَه عندك بالنجمة من قائمة «⋯»" : shelf?.note ?? ""
        let base = id == "fav" ? favs : shelf.flatMap { shelves[$0] } ?? []
        let term = q.trimmingCharacters(in: .whitespaces)
        backButton
        VStack(alignment: .leading, spacing: 2) {
            Text(title).font(.display(size: 20, weight: .bold)).foregroundColor(p.b800)
            if !note.isEmpty { Text(note).font(.app(size: 12)).foregroundColor(p.b600) }
        }
        searchRow("ابحث في \(title)…")
        chips(lib, shelves: shelves, favs: favs.count)
        results(term.isEmpty ? base : base.filter { LibGroup.matches($0, term) }, suras: [],
                empty: !term.isEmpty ? "لا نتائج مطابقة لبحثك." : id == "fav" ? "لم تحفظ شيئاً بعد — احفظ ما تحبّ من قائمة «⋯» في بطاقته." : "لا موادّ هنا بعد.")
    }

    @ViewBuilder
    private func results(_ list: [LibEntry], suras: [LibItem], empty: String) -> some View {
        if !suras.isEmpty {
            sectionTitle("من القرآن الكريم")
            LazyVGrid(columns: [GridItem(.flexible(), spacing: 8), GridItem(.flexible(), spacing: 8)], spacing: 8) {
                ForEach(suras) { s in suraTile(s, mine: false) }
            }
        }
        if list.isEmpty && suras.isEmpty {
            EmptyCard(text: empty)
        } else {
            ForEach(list) { entryCard($0) }
        }
    }

    /// بطاقةُ القائمة: غلافٌ ورمز، والعنوانُ والمؤلّفُ وسطرُ الصيغ، وأزرارُ «اقرأ · استمع · الملفّ»، و«⋯».
    private func entryCard(_ e: LibEntry) -> some View {
        let cover = e.items.first { !$0.cover.isEmpty }.flatMap { absURL($0.cover) }
        let left = e.items.map(\.whereLeft).first { !$0.isEmpty } ?? ""
        let meta = e.type == .series
            ? "\(LibGroup.episodes(e.items.count)) · آخرها \(LibGroup.dayMonth(e.latest))"
            : ([LibGroup.formatsLine(e), e.type == .single ? e.lead.prettySize : ""].filter { !$0.isEmpty }.joined(separator: " · "))
        return HStack(alignment: .top, spacing: 12) {
            Group {
                if let cover {
                    AsyncImage(url: cover) { $0.resizable().scaledToFill() } placeholder: { p.b50 }
                } else {
                    Image(systemName: icon(e)).font(.app(size: 20)).foregroundColor(p.primary)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                        .background(p.b50)
                }
            }
            .frame(width: 56, height: 76)
            .clipShape(RoundedRectangle(cornerRadius: 8))
            .overlay(RoundedRectangle(cornerRadius: 8).stroke(p.b100, lineWidth: 1))
            .accessibilityHidden(true)

            VStack(alignment: .leading, spacing: 4) {
                (e.favorite ? Text("★ ").foregroundColor(Color(hex: 0xF59E0B)) : Text(""))
                    .font(.display(size: 14, weight: .bold))
                + Text(e.title).font(.display(size: 14, weight: .bold)).foregroundColor(p.b800)
                if !e.author.isEmpty {
                    Text(e.author).font(.app(size: 12)).foregroundColor(p.b600).lineLimit(1)
                }
                (Text(meta) + Text(left.isEmpty ? "" : " · " + left).fontWeight(.semibold).foregroundColor(p.b700))
                    .font(.app(size: 12)).foregroundColor(p.b600)
                Flow(spacing: 8, lineSpacing: 8) {
                    if e.type == .series {
                        actionButton("الحلقات", primary: true) { open(e) }
                    } else {
                        ForEach(Array(e.items.enumerated()), id: \.1.id) { i, it in
                            actionButton(e.type == .single && it.kind == "link" ? "افتح الرابط" : LibGroup.action(it.kind), primary: i == 0) { open(it) }
                        }
                    }
                }
                .padding(.top, 4)
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            moreMenu(e)
        }
        .padding(12)
        .card()
    }

    private func actionButton(_ label: String, primary: Bool, _ tap: @escaping () -> Void) -> some View {
        Button(action: tap) {
            Text(label).font(.app(size: 13, weight: .bold))
                .foregroundColor(primary ? .white : p.b700)
                .padding(.horizontal, 16).frame(height: 36)
                .background(RoundedRectangle(cornerRadius: 10).fill(primary ? p.primary : p.b50))
        }
        .buttonStyle(Pressable())
    }

    /// «⋯»: الحفظُ بالنجمة، وللمشرف تعديلُ كلّ صيغةٍ وحذفُها (والسلسلةُ صفحةُ حلقاتها).
    private func moreMenu(_ e: LibEntry) -> some View {
        Menu {
            Button(e.favorite ? "★ أزلها من المحفوظة" : "☆ احفظها عندك") {
                Task {
                    if e.favorite { for it in e.items where it.favorite { await repo.setFavorite(it.id, false) } }
                    else { await repo.setFavorite(e.lead.id, true) }
                }
            }
            if e.type == .series {
                if isAdmin { Section("للمشرف") { Button("إدارة الحلقات") { page = .series(e.lead.id) } } }
            } else if e.items.contains(where: \.canManage) {
                Section("للمشرف") {
                    ForEach(e.items.filter(\.canManage)) { it in
                        let what = e.type == .single ? "المادّة" : LibGroup.noun(it.kind)
                        Button("تعديل \(what)") { shell.goWeb("/library?shelf=\(LibGroup.shelf(e).rawValue)") }
                        Button("حذف \(what)…", role: .destructive) { removing = it }
                    }
                }
            }
        } label: {
            Text("⋯").font(.app(size: 20, weight: .bold)).foregroundColor(p.b700)
                .frame(width: 44, height: 44)
                .contentShape(Rectangle())
        }
        .accessibilityLabel("المزيد: \(e.title)")
    }

    // MARK: صفحةُ السلسلة

    @ViewBuilder
    private func seriesPage(_ lib: LibraryData, _ id: String) -> some View {
        let entries = LibGroup.entries(lib.items)
        backButton
        if let s = entries.first(where: { $0.type == .series && $0.items.contains { $0.id == id } }) {
            VStack(alignment: .leading, spacing: 14) {
                HStack(spacing: 14) {
                    Image(systemName: "waveform").font(.app(size: 24)).foregroundColor(.white)
                        .frame(width: 56, height: 56)
                        .background(RoundedRectangle(cornerRadius: 16).fill(Color.white.opacity(0.1)))
                    VStack(alignment: .leading, spacing: 3) {
                        Text(s.title).font(.display(size: 20, weight: .bold)).foregroundColor(.white)
                        Text([s.author, s.category].filter { !$0.isEmpty }.joined(separator: " · "))
                            .font(.app(size: 13)).foregroundColor(.white.opacity(0.85))
                    }
                }
                Button { open(s.lead) } label: {
                    Label("استمع إلى الحلقة الأحدث", systemImage: "play.fill")
                        .font(.app(size: 15, weight: .bold)).foregroundColor(deep)
                        .frame(maxWidth: .infinity).frame(height: 48)
                        .background(RoundedRectangle(cornerRadius: 12).fill(Color.white))
                }
                .buttonStyle(Pressable())
            }
            .padding(20)
            .background(RoundedRectangle(cornerRadius: 18).fill(deep))

            HStack(alignment: .firstTextBaseline) {
                sectionTitle("الحلقات")
                Spacer()
                Text("\(LibGroup.episodes(s.items.count)) · الأحدث أوّلاً").font(.app(size: 13)).foregroundColor(p.b600)
            }
            VStack(spacing: 0) {
                ForEach(Array(s.items.enumerated()), id: \.1.id) { i, it in
                    if i > 0 { Rectangle().fill(p.b100).frame(height: 1) }
                    episodeRow(it, first: i == 0)
                }
            }
            .card()

            let others = entries.filter { $0.type == .series && $0.key != s.key }
            if !others.isEmpty {
                VStack(alignment: .leading, spacing: 8) {
                    Text("سلاسل أخرى").font(.display(size: 14, weight: .bold)).foregroundColor(p.b700)
                    Flow(spacing: 8, lineSpacing: 8) {
                        ForEach(others) { o in
                            actionButton("\(o.title) (\(LibGroup.episodes(o.items.count)))", primary: false) { page = .series(o.lead.id) }
                        }
                    }
                }
                .padding(16)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(RoundedRectangle(cornerRadius: 14).fill(p.surface))
                .overlay(RoundedRectangle(cornerRadius: 14).strokeBorder(p.b200, style: StrokeStyle(lineWidth: 1, dash: [4, 3])))
            }
        } else {
            EmptyCard(text: "لم تُوجد هذه السلسلة — لعلّ حلقاتها حُذفت.")
        }
    }

    private func episodeRow(_ it: LibItem, first: Bool) -> some View {
        HStack(spacing: 4) {
            Button { open(it) } label: {
                HStack(spacing: 12) {
                    Image(systemName: "play.fill").font(.app(size: 14)).foregroundColor(p.primary)
                        .frame(width: 44, height: 44)
                        .background(Circle().fill(p.b50))
                    VStack(alignment: .leading, spacing: 4) {
                        HStack(spacing: 8) {
                            (it.favorite ? Text("★ ").foregroundColor(Color(hex: 0xF59E0B)) : Text(""))
                            + Text(it.createdAt.map(LibGroup.weekdayDate) ?? it.title).foregroundColor(p.b800)
                            if first, let d = it.createdAt, LibGroup.fresh(d) {
                                Text("جديد").font(.app(size: 11, weight: .bold)).foregroundColor(p.gold600)
                                    .padding(.horizontal, 8).padding(.vertical, 2)
                                    .background(RoundedRectangle(cornerRadius: 8).fill(p.gold500.opacity(0.15)))
                            }
                        }
                        .font(.app(size: 15, weight: .bold))
                        let sub = !it.whereLeft.isEmpty ? it.whereLeft : !it.description.isEmpty ? it.description : it.author
                        if !sub.isEmpty { Text(sub).font(.app(size: 12)).foregroundColor(p.b600).lineLimit(1) }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                .padding(.vertical, 12).padding(.leading, 14)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            Menu {
                Button(it.favorite ? "★ أزلها من المحفوظة" : "☆ احفظها عندك") {
                    Task { await repo.setFavorite(it.id, !it.favorite) }
                }
                if it.canManage {
                    Section("للمشرف") {
                        Button("تعديل الحلقة") { shell.goWeb("/library?series=\(it.id)") }
                        Button("حذف…", role: .destructive) { removing = it }
                    }
                }
            } label: {
                Text("⋯").font(.app(size: 20, weight: .bold)).foregroundColor(p.b700)
                    .frame(width: 44, height: 44)
                    .contentShape(Rectangle())
            }
            .accessibilityLabel("المزيد: \(it.title)")
            .padding(.trailing, 6)
        }
    }

    // MARK: صفحةُ القرآن الكريم

    @ViewBuilder
    private func quranPage(_ lib: LibraryData) -> some View {
        let suras = lib.items.filter { $0.quranSura > 0 }.sorted { $0.quranSura < $1.quranSura }
        let term = q.trimmingCharacters(in: .whitespaces)
        backButton
        HStack(spacing: 12) {
            quranIcon(48)
            VStack(alignment: .leading, spacing: 2) {
                Text("القرآن الكريم").font(.display(size: 20, weight: .bold)).foregroundColor(p.b800)
                Text("\(LibGroup.num(suras.count)) سورة — بخطّ المصحف وتكبير الخطّ").font(.app(size: 12)).foregroundColor(p.b600)
            }
        }
        HStack(spacing: 8) {
            Image(systemName: "magnifyingglass").foregroundColor(p.b500)
            TextField("ابحث عن سورةٍ باسمها أو رقمها", text: $q).font(.app(size: 15))
        }
        .padding(.horizontal, 14)
        .frame(height: 46)
        .background(RoundedRectangle(cornerRadius: 14).fill(p.surface))
        .overlay(RoundedRectangle(cornerRadius: 14).stroke(p.b200, lineWidth: 1))

        if term.isEmpty {
            khatmaCard(suras)
            if let last = suras.filter({ $0.progressAt != nil }).max(by: { ($0.progressAt ?? .distantPast) < ($1.progressAt ?? .distantPast) }) {
                Button { open(last) } label: {
                    HStack(spacing: 12) {
                        Text(LibGroup.num(last.quranSura)).font(.app(size: 13, weight: .bold)).foregroundColor(p.b700)
                            .frame(width: 44, height: 44)
                            .background(RoundedRectangle(cornerRadius: 12).fill(p.gold500.opacity(0.15)))
                        VStack(alignment: .leading, spacing: 2) {
                            Text("تابعِ القراءة · آخرُ سورةٍ فتحتها").font(.app(size: 12)).foregroundColor(p.b600)
                            Text(last.title).font(.app(size: 15, weight: .bold)).foregroundColor(p.b800).lineLimit(1)
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        Text("‹").foregroundColor(p.b400)
                    }
                    .padding(14)
                    .background(RoundedRectangle(cornerRadius: 16).fill(p.gold500.opacity(0.05)))
                    .overlay(RoundedRectangle(cornerRadius: 16).stroke(p.gold500.opacity(0.4), lineWidth: 1))
                }
                .buttonStyle(Pressable())
            }
        }
        let shown = term.isEmpty ? suras : suras.filter { Arabic.contains($0.title, term) || "\($0.quranSura)" == term || LibGroup.num($0.quranSura) == term }
        if shown.isEmpty {
            EmptyCard(text: "لا سورةَ بهذا الاسم.")
        } else {
            LazyVGrid(columns: [GridItem(.flexible(), spacing: 8), GridItem(.flexible(), spacing: 8)], spacing: 8) {
                ForEach(shown) { s in suraTile(s, mine: khatma?.sura == s.quranSura) }
            }
        }
    }

    /// «ختمتي» — موضعُ الختمة في الخادم، يتّصل بين الموقع والتطبيقين. وتُقرأ السورةُ منها بقارئ
    /// الموقع (`?from=khatma`) فهو الذي يُقدّم الختمةَ بالقراءة ويُتمّها.
    @ViewBuilder
    private func khatmaCard(_ suras: [LibItem]) -> some View {
        let sura = suras.first { $0.quranSura == (khatma?.sura ?? 1) }
        if let sura {
            Button { shell.goWeb("/library/\(sura.id)?from=khatma") } label: {
                HStack(spacing: 12) {
                    Text(LibGroup.num(sura.quranSura)).font(.app(size: 13, weight: .bold)).foregroundColor(.white)
                        .frame(width: 44, height: 44)
                        .background(RoundedRectangle(cornerRadius: 12).fill(p.primary))
                    VStack(alignment: .leading, spacing: 3) {
                        Text("ختمتي" + ((khatma?.completed ?? 0) > 0 ? " · أتممتَ \(khatmaCount(khatma?.completed ?? 0)) قبلها" : ""))
                            .font(.app(size: 12, weight: .semibold)).foregroundColor(p.b600)
                        Text(khatma == nil ? "ابدأ ختمةً من سورة الفاتحة" : sura.title)
                            .font(.app(size: 15, weight: .bold)).foregroundColor(p.b800).lineLimit(1)
                        if let k = khatma {
                            GeometryReader { g in
                                ZStack(alignment: .leading) {
                                    Capsule().fill(p.b100)
                                    Capsule().fill(p.gold500).frame(width: max(4, g.size.width * k.progress))
                                }
                            }
                            .frame(height: 6)
                            .padding(.top, 3)
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    if let k = khatma {
                        Text("\(LibGroup.num(Int((k.progress * 100).rounded())))٪").font(.app(size: 12, weight: .semibold)).foregroundColor(p.b600)
                    }
                    Text("‹").foregroundColor(p.b400)
                }
                .padding(14)
                .background(RoundedRectangle(cornerRadius: 16).fill(p.b50.opacity(0.6)))
                .overlay(RoundedRectangle(cornerRadius: 16).stroke(p.b200, lineWidth: 1))
            }
            .buttonStyle(Pressable())
            .accessibilityElement(children: .combine)
        }
    }

    private func khatmaCount(_ n: Int) -> String {
        if n == 1 { return "ختمةً واحدة" }
        if n == 2 { return "ختمتين" }
        if (3...10).contains(n) { return "\(LibGroup.num(n)) ختمات" }
        return "\(LibGroup.num(n)) ختمة"
    }

    private func suraTile(_ s: LibItem, mine: Bool) -> some View {
        Button { open(s) } label: {
            HStack(spacing: 10) {
                Text(LibGroup.num(s.quranSura)).font(.app(size: 11, weight: .bold))
                    .foregroundColor(mine ? .white : p.b700)
                    .frame(width: 32, height: 32)
                    .background(RoundedRectangle(cornerRadius: 8).fill(mine ? p.primary : p.b50))
                VStack(alignment: .leading, spacing: 1) {
                    Text(s.title.replacingOccurrences(of: "سورة ", with: ""))
                        .font(.app(size: 14, weight: .bold)).foregroundColor(p.b800).lineLimit(1)
                    if !s.description.isEmpty {
                        Text(s.description).font(.app(size: 11)).foregroundColor(p.b600).lineLimit(1)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .padding(.horizontal, 10)
            .frame(minHeight: 56)
            .background(RoundedRectangle(cornerRadius: 12).fill(mine ? p.b50.opacity(0.7) : p.surface))
            .overlay(RoundedRectangle(cornerRadius: 12).stroke(mine ? p.b300 : p.b100, lineWidth: 1))
        }
        .buttonStyle(Pressable())
    }

    // MARK: الفتح

    private func open(_ e: LibEntry) {
        if e.type == .series { page = .series(e.lead.id) } else { open(e.lead) }
    }

    private func open(_ item: LibItem) {
        if item.kind == "link" {
            if let u = URL(string: item.linkUrl), u.scheme?.hasPrefix("http") == true { UIApplication.shared.open(u) }
            return
        }
        shell.go("/library/\(item.id)")
    }
}
