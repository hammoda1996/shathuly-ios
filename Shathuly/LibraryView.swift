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
    var hits: Int
    let createdAt: Date?
    var favorite: Bool
    var page: Int
    var seconds: Int
    var progressAt: Date?
    let quranSura: Int
    /// تسجيلٌ معه نصُّه («📖 مع النصّ»)
    var hasText: Bool = false
    /// أيعدّلها هذا المشرف؟ — بحكم الخادم
    var canManage: Bool = false
    /// النصُّ المكتوبُ مادّةً وحدَه — يُفتح في قارئه من صفحة التسجيل.
    var textId: String = ""
    var duration: Int = 0
    var pages: Int = 0
    var thumb: String = ""
    /// تسجيلُ درسٍ مباشر
    var broadcast: Bool = false
    /// كم بلغ منها (٠–١)
    var pct: Double = 0
    var openedAt: Date? = nil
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
                hasText: it.bool("has_text"), canManage: it.bool("can_manage"),
                textId: it.str("text_id"), duration: it.int("duration_seconds"), pages: it.int("pages"),
                thumb: it.str("thumb_url"),
                broadcast: it.bool("broadcast") || it.str("file_url").hasPrefix("/api/uploads/dars-"),
                pct: (it["progress_pct"] as? NSNumber)?.doubleValue ?? 0,
                openedAt: Clock.parse(it.str("opened_at"))
            )
        }
        return LibraryData(categories: cats, items: items)
    }
}

// MARK: - الشاشة

/// صفحاتُ المكتبة — كعناوين الموقع: `?shelf=` و`?series=` و`?quran=1`.
enum LibPage: Equatable {
    case main, shelf(String), series(String), quran, mine(String), col(String)
}

/// بحثُ كلّ صفحةٍ وتصفيتُها — تبقى لها ما بقي التطبيق.
struct LibSearch: Equatable {
    var q = ""
    var filters = Lib.Filters()
    var sort = "new"
    var limit = 30
    var narrowed: Bool { !q.trimmingCharacters(in: .whitespaces).isEmpty || filters.active > 0 }
}

/// المكتبةُ بتصميمها الجديد — كـ`LibraryScreen.kt` في أندرويد: بحثٌ وتصفية، و«تابِع»، وبطاقةُ
/// القرآن، والأقسامُ، وما أُضيف حديثاً؛ وصفحةُ كلّ قسمٍ وسلسلة، والقرآن، و«مكتبتي».
struct LibraryView: View {
    @EnvironmentObject private var repo: Repo
    @EnvironmentObject private var shell: Shell
    @Environment(\.palette) private var p
    @ObservedObject private var audio = Audio.shared
    @ObservedObject private var saved = Saved.shared
    @State private var stack: [LibPage] = LibraryView.remembered
    @State private var states: [String: LibSearch] = LibraryView.kept
    @State private var khatma: Khatma?
    @State private var cols: [LibCollection]?
    @State private var marks: [LibBookmark]?
    @State private var removing: LibItem?
    @State private var filtering: String?
    @State private var adding: LibItem?
    @State private var order: [String]?
    @State private var ask: Ask?
    @State private var answer = ""
    @State private var confirm: Confirm?
    @State private var grid: [String: Bool] = [:]
    @State private var entries: [LibEntry] = []
    @StateObject private var quran = AyahSearch()

    /// تبقى الصفحةُ بين الانتقالات: فالرجوعُ من مادّةٍ يعود إلى قسمها لا إلى رئيسة المكتبة.
    static var remembered: [LibPage] = [.main]
    static var kept: [String: LibSearch] = [:]

    struct Khatma { let sura: Int; let progress: Double; let completed: Int }
    struct Ask { let title: String; let run: (String) -> Void }
    struct Confirm { let title: String; let yes: String; let run: () -> Void }

    private var page: LibPage { stack.last ?? .main }
    private var isAdmin: Bool { shell.isAdmin || repo.snap?.isAdmin == true }
    private var items: [LibItem] { repo.library?.items ?? [] }
    private var suras: [LibItem] { items.filter { $0.quranSura > 0 }.sorted { $0.quranSura < $1.quranSura } }

    var body: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 0) {
                switch page {
                case .main: mainPage
                case .shelf(let id): shelfPage(id)
                case .series(let id): seriesPage(id)
                case .quran: quranPage
                case .mine(let tab): minePage(tab)
                case .col(let id): collectionPage(id)
                }
                StatusLine().padding(.top, 20)
            }
            .padding(.horizontal, 16).padding(.top, 14).padding(.bottom, 24)
            .frame(maxWidth: 760)
            .frame(maxWidth: .infinity)
        }
        .id(pageKey)
        .scrollDismissesKeyboard(.interactively)
        .background(PageBg())
        .refreshable { await repo.refreshLibrary(); await loadKhatma(); await loadCols() }
        .task { await repo.refreshLibraryIfStale() }
        .task { await loadKhatma() }
        .task { await loadCols() }
        .onAppear { entries = Lib.entries(items); applyQuery() }
        .onChange(of: items) { now in entries = Lib.entries(now) }
        .onChange(of: shell.query) { _ in applyQuery() }
        .onChange(of: shell.libraryHome) { _ in stack = [.main] }
        .onChange(of: stack) { new in LibraryView.remembered = new; order = nil }
        .onChange(of: states) { LibraryView.kept = $0 }
        .modifier(LibDialogs(removing: $removing, confirm: $confirm, ask: $ask, answer: $answer) { it in Task { await remove(it) } })
        .sheet(isPresented: Binding(get: { filtering != nil }, set: { if !$0 { filtering = nil } })) {
            let key = filtering ?? "home"
            FilterSheet(base: base(key), term: state(key).q, f: state(key).filters, by: state(key).sort) { f, by in
                states[key, default: LibSearch()].filters = f
                states[key, default: LibSearch()].sort = by
                states[key, default: LibSearch()].limit = 30
            }
            .environment(\.palette, p)
            .presentationDetents([.medium, .large])
        }
        .sheet(item: $adding) { it in
            CollectionSheet(item: it, cols: cols ?? []) { cols = $0 }
                .environment(\.palette, p)
                .presentationDetents([.medium, .large])
        }
    }

    // MARK: التنقّل

    private var pageKey: String {
        switch page {
        case .main: return "home"
        case .shelf(let s): return "shelf-" + s
        case .series(let s): return "series-" + s
        case .quran: return "quran"
        case .mine: return "mine"
        case .col(let s): return "col-" + s
        }
    }

    private func go(_ to: LibPage) { stack.append(to) }
    private func pop() { if stack.count > 1 { stack.removeLast() } }

    /// عنوانٌ جاء من صفحةٍ أخرى (`/library?quran=1` من «الفهرس»، و`?series=` من الحلقة).
    private func applyQuery() {
        let qy = shell.query
        if qy["quran"] == "1" { stack = [.main, .quran] }
        else if let s = qy["series"], !s.isEmpty { stack = [.main, .series(s)] }
        else if let s = qy["shelf"], !s.isEmpty {
            stack = [.main, s == "fav" ? .mine("fav") : .shelf(Lib.cats.contains { $0.id == s } ? s : "all")]
        }
        else if let s = qy["mine"], !s.isEmpty { stack = [.main, .mine(s)] }
        else { return }
        shell.clearQuery()
    }

    private func open(_ item: LibItem) {
        if item.kind == "link", !Lib.isVideo(item) {
            guard let u = URL(string: item.linkUrl), u.scheme?.hasPrefix("http") == true else { return Toast.show("لا رابطَ لهذه المادّة") }
            repo.opened(item.id)
            UIApplication.shared.open(u)
            return
        }
        shell.go("/library/\(item.id)")
    }

    private func state(_ key: String) -> LibSearch { states[key] ?? LibSearch() }

    private func base(_ key: String) -> [LibEntry] {
        guard key.hasPrefix("shelf-"), key != "shelf-all" else { return entries }
        return Lib.inCat(String(key.dropFirst(6)), items, entries)
    }

    // MARK: الجلبُ والحفظ

    private func loadKhatma() async {
        if Demo.on { khatma = Khatma(sura: 2, progress: 0.04, completed: 1); return }
        guard let o = try? await Net.get("/api/me/khatma"), let k = o.obj("khatma") else { return }
        khatma = Khatma(sura: k.int("sura"), progress: (k["progress"] as? NSNumber)?.doubleValue ?? 0, completed: k.int("completed"))
    }

    private func loadCols() async {
        if Demo.on { cols = []; return }
        if cols == nil, let d = repo.store.doc("lib_collections"), let o = (try? JSONSerialization.jsonObject(with: d.0)) as? JSON {
            cols = LibCollection.list(o)
        }
        guard let o = try? await Net.get("/api/library/collections"), let list = LibCollection.list(o) else { return }
        if let d = try? JSONSerialization.data(withJSONObject: o) { repo.store.saveDoc("lib_collections", d) }
        cols = list
    }

    private func remove(_ it: LibItem) async {
        do {
            _ = try await Net.send("DELETE", "/api/library/\(it.id)")
            saved.remove(it)
            repo.dropItem(it.id)
        } catch { Toast.show(Net.message(error)) }
    }

    private func fav(_ e: LibEntry) {
        Task {
            if e.favorite { for it in e.items where it.favorite { await repo.setFavorite(it.id, false) } }
            else { await repo.setFavorite(e.lead.id, true) }
        }
    }

    private func change(_ id: String, _ body: JSON) {
        Task {
            do { _ = try await Net.send("PATCH", "/api/library/collections/\(id)", body) } catch { Toast.show(Net.message(error)) }
            await loadCols()
        }
    }

    private func create(_ name: String) {
        let n = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard n.count >= 2 else { return Toast.show("اكتب اسم المجموعة") }
        Task {
            do {
                let o = try await Net.send("POST", "/api/library/collections", ["name": n])
                await loadCols()
                let id = o.str("id")
                if !id.isEmpty { go(.col(id)) }
            } catch { Toast.show(Net.message(error)) }
        }
    }

    // MARK: قائمةُ «⋯»

    private struct Extra { let label: String; var bad = false; let run: (LibItem) -> Void }

    private func acts(_ extra: Extra? = nil) -> LibActs {
        LibActs(menu: { AnyView(more($0, extra)) }, openSeries: { go(.series($0)) }, open: { open($0) })
    }

    private func more(_ e: LibEntry, _ extra: Extra?) -> some View {
        Menu {
            Button(e.favorite ? "★ أزلها من المحفوظة" : "☆ احفظها عندك") { fav(e) }
            if e.type != .series {
                Button("أضف إلى مجموعة…") { adding = e.lead }
                ForEach(e.items.filter { $0.kind != "link" && !$0.fileUrl.isEmpty && saved.running[$0.id] == nil }) { it in
                    let what = e.type == .work ? " (\(Lib.noun(it.kind)))" : ""
                    if Saved.file(it) != nil {
                        Button("احذفها من الجهاز" + what) { saved.remove(it) }
                    } else {
                        Button("حمّلها لتُفتح بلا شبكة" + what) {
                            Task {
                                let why = await saved.fetch(it)
                                Toast.show(why.isEmpty ? "حُمّلت «\(it.title)» — تُفتح الآن بلا شبكة" : why)
                            }
                        }
                    }
                }
            }
            if let extra { Button(extra.label, role: extra.bad ? .destructive : nil) { extra.run(e.lead) } }
            adminActs(e)
        } label: {
            Text("⋯").font(.app(size: 20, weight: .bold)).foregroundColor(p.b700)
                .frame(width: 44, height: 44).contentShape(Rectangle())
        }
        .accessibilityLabel("المزيد: \(e.title)")
    }

    @ViewBuilder
    private func adminActs(_ e: LibEntry) -> some View {
        if e.type == .series {
            if isAdmin, page != .series(e.lead.id) { Section("للمشرف") { Button("إدارة الحلقات") { go(.series(e.lead.id)) } } }
        } else if isAdmin || e.items.contains(where: \.canManage) {
            Section("للمشرف") {
                if isAdmin {
                    ForEach(e.items.filter { $0.kind == "audio" && !$0.fileUrl.isEmpty }) { it in
                        Button("تنزيل الصوت") { Task { await saved.export(it) } }
                    }
                }
                ForEach(e.items.filter(\.canManage)) { it in
                    let what = e.type == .single ? "المادّة" : Lib.noun(it.kind)
                    Button("تعديل \(what)") { shell.goWeb("/library") }
                    Button("حذف \(what)…", role: .destructive) { removing = it }
                }
            }
        }
    }

    // MARK: الأجزاء المشتركة

    private func rows(_ list: [LibEntry], _ extra: Extra? = nil, tools: Bool = true) -> some View {
        let a = acts(extra)
        return RowPanel(items: list) { LibRow(entry: $0, acts: a, tools: tools) }
    }

    private func h2(_ t: String) -> some View { Text(t).font(.display(size: 15)).foregroundColor(p.b800) }

    private func backTo(_ label: String = "المكتبة") -> some View {
        Button { pop() } label: {
            HStack(spacing: 4) {
                Glyph(Li.back, 20, p.b700)
                Text(label).font(.app(size: 14, weight: .bold)).foregroundColor(p.b700).lineLimit(1)
            }
            .frame(minHeight: 44).contentShape(Rectangle())
        }
        .buttonStyle(Pressable())
        .accessibilityLabel("رجوع إلى \(label)")
    }

    @ViewBuilder
    private func head(_ title: String, _ note: String = "", back: String = "المكتبة") -> some View {
        backTo(back)
        Text(title).font(.display(size: 20)).foregroundColor(p.b800)
        if !note.isEmpty { Text(note).font(.app(size: 13)).foregroundColor(p.b600).padding(.top, 2) }
    }

    private func square(_ mark: Mark, _ label: String, box: CGFloat = 48, on: Bool = false, _ tap: @escaping () -> Void) -> some View {
        Button(action: tap) {
            Glyph(mark, 20, on ? p.onPrimary : p.b700)
                .frame(width: box, height: box)
                .flat(on ? p.primary : p.surface, radius: box > 46 ? 16 : 12, line: on ? p.primary : p.sand200)
        }
        .buttonStyle(Pressable())
        .accessibilityLabel(label)
    }

    private func query(_ key: String) -> Binding<String> {
        Binding(get: { state(key).q }, set: { v in
            states[key, default: LibSearch()].q = v
            states[key, default: LibSearch()].limit = 30
        })
    }

    @ViewBuilder
    private func searchBar(_ key: String, _ hint: String, extra: AnyView? = nil) -> some View {
        let s = state(key)
        let n = s.filters.active
        HStack(spacing: 8) {
            SearchBox(hint: hint, text: query(key))
            square(Li.sliders, n > 0 ? "التصفية والترتيب — \(arNum(n)) مفعّلة" : "التصفية والترتيب", on: n > 0 || s.sort != "new") { filtering = key }
                .overlay(alignment: .topTrailing) {
                    if n > 0 {
                        Text(arNum(n)).font(.app(size: 11, weight: .bold)).foregroundColor(Color(hex: 0x1F4233))
                            .frame(width: 20, height: 20)
                            .background(Circle().fill(p.fillGold)).overlay(Circle().stroke(p.surface, lineWidth: 2))
                            .offset(x: -4, y: -4)
                    }
                }
            if let extra { extra }
        }
        .padding(.top, 16)
        let on = activeChips(key)
        if !on.isEmpty {
            Flow(spacing: 8, lineSpacing: 8) {
                ForEach(on) { c in
                    Button { c.off() } label: {
                        HStack(spacing: 6) {
                            Text(c.id).font(.app(size: 13, weight: .bold)).lineLimit(1)
                            Glyph(Ic.close, 14, p.b800)
                        }
                        .foregroundColor(p.b800)
                        .padding(.leading, 14).padding(.trailing, 10).frame(height: 36)
                        .background(Capsule().fill(p.b100))
                    }
                    .buttonStyle(Pressable())
                    .accessibilityLabel("ارفع: \(c.id)")
                }
            }
            .padding(.top, 12)
        }
    }

    private struct ActiveChip: Identifiable { let id: String; let off: () -> Void }

    private func activeChips(_ key: String) -> [ActiveChip] {
        let s = state(key), f = s.filters
        var out: [ActiveChip] = []
        func add(_ label: String, _ off: @escaping (inout LibSearch) -> Void) {
            out.append(ActiveChip(id: label) { off(&states[key, default: LibSearch()]) })
        }
        if !f.kind.isEmpty { add(Lib.kinds.first { $0.id == f.kind }?.label ?? "") { $0.filters.kind = "" } }
        if !f.topic.isEmpty { add(f.topic) { $0.filters.topic = "" } }
        if !f.author.isEmpty { add(Lib.authors(base(key)).first { $0.key == f.author }?.name ?? f.author) { $0.filters.author = "" } }
        if !f.period.isEmpty {
            let range = [f.from.map { "من " + Lib.dayMonth($0) } ?? "", f.to.map { "إلى " + Lib.dayMonth($0) } ?? ""].filter { !$0.isEmpty }.joined(separator: " ")
            add(f.period == "range" && !range.isEmpty ? range : Lib.periods.first { $0.id == f.period }?.label ?? "") {
                $0.filters.period = ""
                $0.filters.from = nil
                $0.filters.to = nil
            }
        }
        if s.sort != "new" { add(Lib.sorts.first { $0.id == s.sort }?.label ?? "") { $0.sort = "new" } }
        return out
    }

    @ViewBuilder
    private func results(_ key: String, _ all: [LibEntry], empty: String, suras: [LibItem] = [], tiled: Bool = false) -> some View {
        let s = state(key)
        let list = Lib.sort(Lib.filter(all, s.filters, s.q), s.sort)
        let total = list.count + suras.count
        if total == 0 {
            VStack(spacing: 16) {
                Text(s.narrowed ? "لا نتائج مطابقة — جرّب كلمةً أقصر، أو خفّف التصفية." : empty)
                    .font(.app(size: 14)).foregroundColor(p.b700).multilineTextAlignment(.center)
                if s.narrowed { SolidButton(label: "امسح البحث والتصفية", main: false) { states[key] = LibSearch() } }
            }
            .frame(maxWidth: .infinity).padding(.horizontal, 24).padding(.vertical, 40)
            .flat()
        } else {
            if s.narrowed { Text(Lib.resultsWord(total)).font(.app(size: 13)).foregroundColor(p.b600).padding(.bottom, 16) }
            if !suras.isEmpty {
                Text("من القرآن الكريم").font(.display(size: 14)).foregroundColor(p.b800).padding(.bottom, 8)
                suraGrid(suras).padding(.bottom, list.isEmpty ? 0 : 16)
            }
            let shown = Array(list.prefix(s.limit))
            if !shown.isEmpty {
                if !tiled { rows(shown) }
                else if shown[0].lead.kind == "link" {
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 156), spacing: 12, alignment: .top)], spacing: 20) {
                        ForEach(shown) { VideoCard(entry: $0, acts: acts()) }
                    }
                } else {
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 100), spacing: 12, alignment: .top)], spacing: 20) {
                        ForEach(shown) { BookCard(entry: $0, acts: acts()) }
                    }
                }
            }
            if list.count > shown.count {
                OutlineButton(label: "اعرض المزيد (\(arNum(list.count - shown.count)))") { states[key, default: LibSearch()].limit += 30 }
                    .padding(.top, 16)
            }
        }
    }

    /// قبل وصول المكتبة: هياكلُ السطور، أو سببُ تعذّرها.
    @ViewBuilder
    private var waiting: some View {
        if repo.libraryError.isEmpty { Bones() } else { BlankCard(text: "\(repo.libraryError) — اسحب الشاشةَ للأسفل لتُعاد المحاولة") }
    }

    // MARK: الرئيسة

    @ViewBuilder
    private var mainPage: some View {
        let s = state("home")
        HStack(spacing: 8) {
            VStack(alignment: .leading, spacing: 2) {
                Text("مكتبة الملتقى").font(.display(size: 20)).foregroundColor(p.b800)
                Text(repo.library == nil ? "جارٍ الجلب…" : Lib.itemsWord(items.count)).font(.app(size: 13)).foregroundColor(p.b600)
            }
            .lead()
            Button { go(.mine("started")) } label: {
                HStack(spacing: 8) {
                    Glyph(Li.shelf, 20, p.b600)
                    Text("مكتبتي").font(.app(size: 14, weight: .bold)).foregroundColor(p.b800)
                }
                .padding(.horizontal, 14).frame(minHeight: 44)
                .flat(radius: 12, line: p.sand200)
            }
            .buttonStyle(Pressable())
            if isAdmin { square(Ic.plus, "إضافة مادّة إلى المكتبة", box: 44) { shell.goWeb("/library") } }
        }
        searchBar("home", "ابحث في المكتبة كلِّها…")
        Color.clear.frame(height: 20)
        if repo.library == nil { waiting }
        else if s.narrowed || s.sort != "new" {
            let t = s.q.trimmingCharacters(in: .whitespaces)
            results("home", entries, empty: "المكتبة فارغة بعد.",
                    suras: s.filters.active > 0 || t.isEmpty ? [] : suras.filter { Arabic.contains($0.title, t) })
        } else { homeParts }
    }

    @ViewBuilder
    private var homeParts: some View {
        let open = Lib.unfinished(items).filter { !audio.isMine($0.id) }
        let recent = open.first.flatMap { Date().timeIntervalSince($0.progressAt ?? .distantPast) < 36000 ? $0 : nil }
        let favs = items.filter(\.favorite).count
        VStack(alignment: .leading, spacing: 16) {
            if let recent { continueCard(recent, open.count - 1) }
            else if !open.isEmpty || favs > 0 { shelfLine(open.count, favs) }
            if !suras.isEmpty { quranBanner }
            cats
        }
        if !entries.isEmpty {
            HStack {
                h2("أُضيف حديثاً")
                Spacer()
                Button { go(.shelf("all")) } label: {
                    HStack(spacing: 2) {
                        Text("المكتبة كلُّها").font(.app(size: 14, weight: .bold)).foregroundColor(p.b700)
                        Glyph(Li.forward, 16, p.b700)
                    }
                    .frame(minHeight: 44).contentShape(Rectangle())
                }
                .buttonStyle(Pressable())
            }
            .padding(.top, 20)
            rows(Array(entries.prefix(6))).padding(.top, 6)
        }
    }

    private func shelfLine(_ open: Int, _ favs: Int) -> some View {
        let bits = [open > 0 ? "\(Lib.itemsWord(open)) لم تُتمّها" : "", favs > 0 ? "\(arNum(favs)) محفوظة" : ""].filter { !$0.isEmpty }.joined(separator: " · ")
        return Button { go(.mine(open > 0 ? "started" : "fav")) } label: {
            HStack(spacing: 12) {
                Glyph(Li.shelf, 20, p.b600)
                (Text("تابِع من مكتبتك").bold().foregroundColor(p.b800) + Text(" — \(bits)").foregroundColor(p.b700))
                    .font(.app(size: 14)).multilineTextAlignment(.leading).lead()
                Glyph(Li.forward, 16, p.b600)
            }
            .padding(.horizontal, 16).padding(.vertical, 8).frame(minHeight: 56)
            .flat()
        }
        .buttonStyle(Pressable())
    }

    private func continueCard(_ it: LibItem, _ others: Int) -> some View {
        let listen = it.kind == "audio"
        return VStack(spacing: 0) {
            HStack(spacing: 12) {
                if listen { QuickPlay(item: it, box: 56) }
                else if it.kind == "pdf" { BookCover(item: it, width: 48, plain: true) }
                else { IconTile(mark: Li.text, tint: p.fill600, bg: p.b50, box: 56, size: 20, radius: 12) }
                VStack(alignment: .leading, spacing: 4) {
                    Text(listen ? "تابِع الاستماع" : "تابِع القراءة").font(.app(size: 13, weight: .bold)).foregroundColor(p.b600)
                    Text(it.title).font(.app(size: 16, weight: .bold)).foregroundColor(p.b800).lineLimit(1)
                    Text([it.author, Lib.whereLeft(it)].filter { !$0.isEmpty }.joined(separator: " · "))
                        .font(.app(size: 13)).foregroundColor(p.b600).lineLimit(1)
                    PctTrack(value: max(0.03, Lib.pct(it)))
                }
                .lead()
            }
            .padding(12)
            .contentShape(Rectangle())
            .onTapGesture { open(it) }
            .accessibilityAction { open(it) }
            if others > 0 {
                Hr()
                Button { go(.mine("started")) } label: {
                    HStack {
                        Text("وبقي غيرُها ممّا لم تُتمّه (\(arNum(others)))").font(.app(size: 13, weight: .bold)).foregroundColor(p.b700)
                        Spacer()
                        Glyph(Li.forward, 16, p.b700)
                    }
                    .padding(.horizontal, 16).frame(minHeight: 44).contentShape(Rectangle())
                }
                .buttonStyle(Pressable())
            }
        }
        .flat()
    }

    private var emblem: some View { Image("QuranEmblem").resizable().scaledToFit().accessibilityHidden(true) }

    private var quranBanner: some View {
        let at = khatma.flatMap { k in suras.first { $0.quranSura == k.sura } }
        let pct = khatma?.progress ?? 0
        return Button { go(.quran) } label: {
            HStack(spacing: 16) {
                emblem.frame(width: 56, height: 56)
                VStack(alignment: .leading, spacing: 2) {
                    Text("القرآن الكريم").font(.display(size: 18)).foregroundColor(.white)
                    Text(at.map { "ختمتي عند \($0.title) — \(arNum(Int((pct * 100).rounded())))٪" } ?? "\(arNum(suras.count)) سورة — بخطّ المصحف")
                        .font(.app(size: 14)).foregroundColor(.white.opacity(0.9))
                    if at != nil { PctTrack(value: max(0.01, pct), fill: Color(hex: 0xD6B780), bed: .white.opacity(0.2)).padding(.top, 6) }
                }
                .lead()
                Glyph(Li.forward, 20, .white.opacity(0.8))
            }
            .padding(16)
            .background(RoundedRectangle(cornerRadius: 16).fill(deepGreen))
        }
        .buttonStyle(Pressable())
    }

    private var cats: some View {
        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 10), count: 3), spacing: 10) {
            ForEach(Lib.cats) { c in
                let n = Lib.inCat(c.id, items, entries).count
                Button { go(.shelf(c.id)) } label: {
                    VStack(spacing: 6) {
                        Glyph(c.icon, 28, p.fill600)
                        Text(c.title).font(.app(size: 13, weight: .bold)).foregroundColor(p.b800)
                            .multilineTextAlignment(.center).lineLimit(2).minimumScaleFactor(0.85)
                        Text(arNum(n)).font(.app(size: 12)).foregroundColor(p.b600)
                    }
                    .padding(.horizontal, 2).padding(.vertical, 12)
                    .frame(maxWidth: .infinity, minHeight: 104)
                    .flat()
                }
                .buttonStyle(Pressable())
                .accessibilityLabel("\(c.title)، \(arNum(n))")
            }
        }
    }

    // MARK: صفحةُ القسم

    @ViewBuilder
    private func shelfPage(_ id: String) -> some View {
        let cat = Lib.cats.first { $0.id == id }
        let key = "shelf-" + id
        let title = cat?.title ?? "المكتبة كلُّها"
        let tiled = id == "books" || id == "videos"
        let isGrid = tiled && (grid[id] ?? (Keep.get("library_layout_" + id) != "list"))
        head(title, cat?.note ?? "")
        searchBar(key, cat == nil ? "ابحث في المكتبة كلِّها…" : "ابحث في \(title)…", extra: !tiled ? nil : AnyView(
            square(isGrid ? Li.list : Li.grid, isGrid ? "اعرضها سطوراً" : "اعرضها شبكة") {
                grid[id] = !isGrid
                Keep.put("library_layout_" + id, isGrid ? "list" : "grid")
            }
        ))
        Color.clear.frame(height: 16)
        if repo.library == nil { waiting } else {
            let shared = id == "lessons" && !state(key).narrowed ? (cols ?? []).filter(\.isPublic) : []
            if !shared.isEmpty {
                h2("مجموعاتٌ رتّبها المشرفون")
                folders(shared).padding(.top, 8).padding(.bottom, 16)
            }
            results(key, base(key), empty: "لا موادّ في هذا القسم بعد.", tiled: isGrid)
        }
    }

    // MARK: السلسلة

    @ViewBuilder
    private func seriesPage(_ id: String) -> some View {
        if repo.library == nil { waiting }
        else if let e = entries.first(where: { $0.type == .series && $0.items.contains { $0.id == id } }) {
            let order = e.items.sorted { ($0.createdAt ?? .distantPast) < ($1.createdAt ?? .distantPast) }
            backTo("الدروس والمجالس")
            hero(e, order).padding(.top, 8)
            HStack {
                h2("الحلقات")
                Spacer()
                Text("الأحدث أوّلاً").font(.app(size: 13)).foregroundColor(p.b600)
            }
            .padding(.top, 20)
            let a = acts()
            RowPanel(items: e.items) { LibRow(entry: Lib.single($0), acts: a, episode: (order, e.title)) }.padding(.top, 10)
            let others = entries.filter { $0.type == .series && $0.key != e.key }
            if !others.isEmpty {
                h2("سلاسل أخرى").padding(.top, 20)
                rows(others, tools: false).padding(.top, 8)
            }
        } else {
            backTo()
            BlankCard(text: "لم تُوجد هذه السلسلة — لعلّ حلقاتها حُذفت.").padding(.top, 12)
        }
    }

    private func hero(_ e: LibEntry, _ order: [LibItem]) -> some View {
        let heard = e.items.filter(Lib.done).count
        let next = order.first(where: Lib.started) ?? order.first { !Lib.done($0) } ?? order[0]
        let latest = e.items[0]
        return VStack(alignment: .leading, spacing: 16) {
            HStack(spacing: 14) {
                IconTile(mark: Li.wave, tint: .white, bg: .white.opacity(0.1), box: 56, size: 28)
                VStack(alignment: .leading, spacing: 2) {
                    Text(e.title).font(.display(size: 20)).foregroundColor(.white).fixedSize(horizontal: false, vertical: true)
                    Text([e.author, e.category].filter { !$0.isEmpty }.joined(separator: " · ")).font(.app(size: 14)).foregroundColor(.white.opacity(0.9))
                }
            }
            Text(Lib.episodes(e.items.count) + (heard == 0 ? "" : heard == e.items.count ? " — سمعتَها كلَّها" : " — سمعتَ منها \(arNum(heard))"))
                .font(.app(size: 14)).foregroundColor(.white.opacity(0.9))
            HStack(spacing: 10) {
                Button { audio.play(latest, order, name: e.title, at: 0) } label: {
                    HStack(spacing: 8) {
                        Glyph(Li.play, 20, deepGreen)
                        Text("الأحدث").font(.app(size: 15, weight: .bold)).foregroundColor(deepGreen)
                    }
                    .frame(maxWidth: .infinity, minHeight: 48)
                    .background(RoundedRectangle(cornerRadius: 12).fill(Color.white))
                }
                .buttonStyle(Pressable())
                if next.id != latest.id {
                    Button { audio.play(next, order, name: e.title, at: 0) } label: {
                        Text(Lib.started(next) || heard > 0 ? "تابِع السلسلة" : "من أوّلها").font(.app(size: 15, weight: .bold)).foregroundColor(.white)
                            .frame(maxWidth: .infinity, minHeight: 48)
                            .overlay(RoundedRectangle(cornerRadius: 12).stroke(Color.white.opacity(0.4), lineWidth: 1))
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(Pressable())
                }
            }
        }
        .padding(20).lead()
        .background(RoundedRectangle(cornerRadius: 16).fill(deepGreen))
    }

    // MARK: القرآن الكريم

    @ViewBuilder
    private var quranPage: some View {
        let all = suras
        backTo()
        HStack(spacing: 12) {
            emblem.frame(width: 48, height: 48)
            VStack(alignment: .leading, spacing: 2) {
                Text("القرآن الكريم").font(.display(size: 20)).foregroundColor(p.b800)
                Text((all.isEmpty ? "" : "\(arNum(all.count)) سورة — ") + "بخطّ المصحف وتكبير الخطّ").font(.app(size: 13)).foregroundColor(p.b600)
            }
        }
        if repo.library == nil { waiting.padding(.top, 16) } else {
            VStack(alignment: .leading, spacing: 8) {
                SearchBox(hint: "كلمةٌ من آية، أو اسمُ سورة", text: $quran.q).padding(.horizontal, 12)
                if quran.term.isEmpty { quranIndex(all) } else { quranHits(all) }
            }
            .padding(.vertical, 12)
            .flat()
            .padding(.top, 16)
        }
    }

    @ViewBuilder
    private func quranIndex(_ all: [LibItem]) -> some View {
        if let s = all.first(where: { $0.quranSura == (khatma?.sura ?? 1) }) {
            let n = khatma?.completed ?? 0
            suraRow(s, "ختمتي" + (n > 0 ? " · أتممتَ \(khatmaCount(n)) قبلها" : ""), khatma == nil ? "ابدأ ختمةً من سورة الفاتحة" : s.title,
                    badge: p.primary, ink: p.onPrimary, bg: p.b50.opacity(0.6), line: p.b200,
                    pct: khatma.map { "\(arNum(Int(($0.progress * 100).rounded())))٪" } ?? "", bar: khatma?.progress) {
                shell.goWeb("/library/\(s.id)?from=khatma")
            }
        }
        if let last = all.filter({ $0.progressAt != nil }).max(by: { ($0.progressAt ?? .distantPast) < ($1.progressAt ?? .distantPast) }) {
            suraRow(last, "تابعِ القراءة · آخرُ سورةٍ فتحتها", last.title, badge: p.gold500.opacity(0.15), ink: p.b700,
                    bg: p.gold500.opacity(0.05), line: p.gold500.opacity(0.4), pct: "", bar: nil) { open(last) }
        }
        Hr().padding(.top, 4)
        suraGrid(all, small: false).padding(.horizontal, 12).padding(.top, 4)
    }

    /// «ختمتي» تُقرأ بقارئ الموقع (`?from=khatma`) فهو الذي يُقدّم الختمةَ بالقراءة ويُتمّها.
    private func suraRow(_ s: LibItem, _ top: String, _ label: String, badge: Color, ink: Color, bg: Color, line: Color,
                         pct: String, bar: Double?, _ tap: @escaping () -> Void) -> some View {
        Button(action: tap) {
            HStack(spacing: 12) {
                Text(arNum(s.quranSura)).font(.app(size: 13, weight: .bold)).foregroundColor(ink)
                    .frame(width: 44, height: 44).background(RoundedRectangle(cornerRadius: 12).fill(badge))
                VStack(alignment: .leading, spacing: 2) {
                    Text(top).font(.app(size: 13)).foregroundColor(p.b600)
                    Text(label).font(.app(size: 15, weight: .bold)).foregroundColor(p.b800).lineLimit(1)
                    if let bar { PctTrack(value: max(0.03, bar)).padding(.top, 4) }
                }
                .lead()
                if !pct.isEmpty { Text(pct).font(.app(size: 13)).foregroundColor(p.b600) }
                Glyph(Li.forward, 16, p.b600)
            }
            .padding(14)
            .flat(bg, line: line)
        }
        .buttonStyle(Pressable())
        .padding(.horizontal, 12)
    }

    private func khatmaCount(_ n: Int) -> String {
        if n == 1 { return "ختمةً واحدة" }
        if n == 2 { return "ختمتين" }
        return "\(arNum(n)) \((3...10).contains(n) ? "ختمات" : "ختمة")"
    }

    private func suraGrid(_ list: [LibItem], small: Bool = true) -> some View {
        LazyVGrid(columns: [GridItem(.adaptive(minimum: 150), spacing: 8)], spacing: 8) {
            ForEach(list) { s in
                let here = !small && khatma?.sura == s.quranSura
                Button { open(s) } label: {
                    HStack(spacing: 10) {
                        Text(arNum(s.quranSura)).font(.app(size: 12, weight: .bold)).foregroundColor(here ? p.onPrimary : p.b700)
                            .frame(width: 32, height: 32).background(RoundedRectangle(cornerRadius: 8).fill(here ? p.primary : p.b50))
                        VStack(alignment: .leading, spacing: 0) {
                            Text(small ? s.title : s.title.replacingOccurrences(of: "سورة ", with: ""))
                                .font(.app(size: 14, weight: .bold)).foregroundColor(p.b800).lineLimit(1)
                            if !small, !s.description.isEmpty { Text(s.description).font(.app(size: 12)).foregroundColor(p.b600).lineLimit(1) }
                        }
                        .lead()
                    }
                    .padding(.horizontal, 10).padding(.vertical, 8).frame(minHeight: small ? 52 : 56)
                    .flat(here ? p.b50.opacity(0.7) : p.surface, radius: small ? 16 : 12, line: here ? p.b300 : nil)
                }
                .buttonStyle(Pressable())
            }
        }
    }

    @ViewBuilder
    private func quranHits(_ all: [LibItem]) -> some View {
        let t = quran.term
        let named = all.filter { Arabic.contains($0.title, t) }
        Hr()
        VStack(alignment: .leading, spacing: 8) {
            if !named.isEmpty { suraGrid(named, small: false) }
            if t.count >= 2 {
                if quran.asked != t { say("جارٍ البحث في الآيات…") }
                else if !quran.error.isEmpty { FormNote(text: quran.error) }
                else if quran.hits.isEmpty { if named.isEmpty { say("لا آيةَ فيها «\(t)»") } }
                else {
                    Text("\(arNum(quran.total)) آية" + (quran.total > quran.hits.count ? " — أوّلُ \(arNum(quran.hits.count)) منها" : ""))
                        .font(.app(size: 12, weight: .bold)).foregroundColor(p.b600)
                    ForEach(quran.hits) { h in
                        Button { shell.goWeb("/library/\(h.item)?from=quran&ayah=\(h.ayah)") } label: {
                            VStack(alignment: .leading, spacing: 4) {
                                Text("\(h.title) · الآية \(arNum(h.ayah))").font(.app(size: 12, weight: .bold)).foregroundColor(p.gold600)
                                Text(h.text).font(.custom(Mushaf.hafs, fixedSize: 18 * Typeface.scale)).foregroundColor(p.b800)
                                    .lineSpacing(6).lineLimit(3).multilineTextAlignment(.leading)
                            }
                            .padding(.horizontal, 12).padding(.vertical, 10).lead()
                            .flat(radius: 12, line: p.b100)
                        }
                        .buttonStyle(Pressable())
                    }
                }
            }
        }
        .padding(.horizontal, 12).padding(.top, 4)
    }

    private func say(_ t: String) -> some View {
        Text(t).font(.app(size: 13)).foregroundColor(p.b600).frame(maxWidth: .infinity).padding(.vertical, 16)
    }

    // MARK: مكتبتي

    private struct MineTab { let id: String; let label: String; let icon: Mark }
    private static let tabs = [
        MineTab(id: "started", label: "لم تُتمّها", icon: Li.wave), MineTab(id: "fav", label: "المحفوظة", icon: Li.star),
        MineTab(id: "history", label: "السجلّ", icon: Li.history), MineTab(id: "collections", label: "مجموعاتي", icon: Li.folder),
        MineTab(id: "marks", label: "العلامات", icon: Li.mark),
    ]

    @ViewBuilder
    private func minePage(_ tab: String) -> some View {
        let at = Self.tabs.contains { $0.id == tab } ? tab : "started"
        head("مكتبتي")
        HStack(spacing: 4) {
            ForEach(Self.tabs, id: \.id) { t in
                let on = t.id == at
                Button { stack[stack.count - 1] = .mine(t.id) } label: {
                    VStack(spacing: 4) {
                        Glyph(t.icon, 20, on ? p.onPrimary : p.b700)
                        Text(t.label).font(.app(size: 12, weight: .bold)).foregroundColor(on ? p.onPrimary : p.b700).lineLimit(1).minimumScaleFactor(0.75)
                    }
                    .frame(maxWidth: .infinity, minHeight: 56)
                    .background(RoundedRectangle(cornerRadius: 12).fill(on ? p.primary : .clear))
                    .contentShape(Rectangle())
                }
                .buttonStyle(Pressable())
                .accessibilityAddTraits(on ? .isSelected : [])
            }
        }
        .padding(4)
        .flat()
        .padding(.vertical, 16)
        if repo.library == nil { waiting } else {
            switch at {
            case "fav":
                let l = entries.filter(\.favorite)
                if l.isEmpty { BlankCard(text: "لم تحفظ شيئاً بعد — احفظ ما تحبّ من قائمة «⋯» في بطاقته.") } else { rows(l) }
            case "history": history
            case "marks": marksTab
            case "collections": collectionsTab
            default:
                let l = Lib.unfinished(items)
                if l.isEmpty { BlankCard(text: "ما تبدأ قراءته أو سماعه ولا تُتمّه يُحفظ هنا بموضعه، فترجع إليه متى شئت.") }
                else { rows(l.map(Lib.single), Extra(label: "أزلها من هذه القائمة", run: forget)) }
            }
        }
    }

    private func forget(_ it: LibItem) {
        Task {
            do {
                if !Demo.on { _ = try await Net.send("DELETE", "/api/library/\(it.id)/progress") }
                for k in ["lib_sec_", "lib_at_", "lib_page_", "read_pos_"] { Keep.put(k + it.id, "0") }
                repo.patchItem(it.id) { $0.progressAt = nil; $0.page = 0; $0.seconds = 0; $0.pct = 0 }
            } catch { Toast.show(Net.message(error)) }
        }
    }

    private struct Day: Identifiable { let id: String; let list: [LibItem] }

    private var days: [Day] {
        let list = Array(items.filter { $0.openedAt != nil }.sorted { $0.openedAt! > $1.openedAt! }.prefix(100))
        let today = Calendar.current.startOfDay(for: Date())
        func back(_ n: Double) -> Date { today.addingTimeInterval(-n * 86400) }
        let cuts: [(String, Date, Date)] = [("اليوم", today, .distantFuture), ("أمس", back(1), today),
                                            ("هذا الأسبوع", back(6), back(1)), ("قبل ذلك", .distantPast, back(6))]
        return cuts.map { c in Day(id: c.0, list: list.filter { $0.openedAt! >= c.1 && $0.openedAt! < c.2 }) }.filter { !$0.list.isEmpty }
    }

    @ViewBuilder
    private var history: some View {
        let all = days
        if all.isEmpty { BlankCard(text: "ما تفتحه من المكتبة يُقيَّد هنا لك وحدَك — ولك أن تمحوه.") } else {
            ForEach(all) { d in
                h2(d.id).padding(.top, d.id == all[0].id ? 0 : 20)
                rows(d.list.map(Lib.single), Extra(label: "امحُها من السجلّ") { clear($0.id) }).padding(.top, 8)
            }
            OutlineButton(label: "امحُ السجلّ") {
                confirm = Confirm(title: "تمحو سجلَّ ما فتحتَه كلَّه؟ (لا يمسّ المحفوظةَ ولا مواضعَ القراءة)", yes: "امحُه") { clear("") }
            }
            .padding(.top, 20)
        }
    }

    private func clear(_ id: String) {
        Task {
            do {
                if !Demo.on { _ = try await Net.send("DELETE", "/api/library/history" + (id.isEmpty ? "" : "?id=\(id)")) }
                repo.patchItems { if id.isEmpty || $0.id == id { $0.openedAt = nil } }
            } catch { Toast.show(Net.message(error)) }
        }
    }

    private struct MarkRow: Identifiable { let mark: LibBookmark; let item: LibItem; var id: String { mark.id } }

    @ViewBuilder
    private var marksTab: some View {
        Group {
            if let marks {
                let list = marks.compactMap { m in items.first { $0.id == m.item }.map { MarkRow(mark: m, item: $0) } }
                if list.isEmpty { BlankCard(text: "ضع علامةً في كتابٍ أو تسجيلٍ أو نصٍّ بزرّ «علامة» في صفحته، فتجدها هنا وترجع إلى موضعها.") }
                else { RowPanel(items: list) { markRow($0) } }
            } else { Bones(n: 3) }
        }
        .task {
            if Demo.on { marks = []; return }
            if let o = try? await Net.get("/api/library/bookmarks") { marks = LibBookmark.list(o) } else if marks == nil { marks = [] }
        }
    }

    private func markRow(_ r: MarkRow) -> some View {
        HStack(spacing: 0) {
            Button {
                BookView.jump = (r.item.id, r.mark.at)
                open(r.item)
            } label: {
                HStack(spacing: 12) {
                    Glyph(Li.mark, 20, p.gold600)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(r.mark.note.isEmpty ? r.item.title : r.mark.note).font(.app(size: 15, weight: .bold)).foregroundColor(p.b800).lineLimit(1)
                        Text([r.mark.note.isEmpty ? "" : r.item.title, r.mark.place].filter { !$0.isEmpty }.joined(separator: " · "))
                            .font(.app(size: 13)).foregroundColor(p.b600).lineLimit(1)
                    }
                    .lead()
                }
                .padding(.leading, 14).frame(minHeight: 60).contentShape(Rectangle())
            }
            .buttonStyle(Pressable())
            Menu {
                Button("احذف العلامة", role: .destructive) {
                    marks?.removeAll { $0.id == r.mark.id }
                    Task { _ = try? await Net.send("DELETE", "/api/library/bookmarks?id=\(r.mark.id)") }
                }
            } label: { dots }
                .accessibilityLabel("المزيد: علامة في \(r.item.title)")
        }
        .padding(.trailing, 4)
    }

    private var dots: some View {
        Text("⋯").font(.app(size: 20, weight: .bold)).foregroundColor(p.b700).frame(width: 44, height: 44).contentShape(Rectangle())
    }

    // MARK: المجموعات

    private func folders(_ list: [LibCollection]) -> some View {
        RowPanel(items: list) { c in
            Button { go(.col(c.id)) } label: {
                HStack(spacing: 12) {
                    IconTile(mark: Li.folder, tint: p.fill600, bg: p.b50, box: 44, size: 20, radius: 12)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(c.name).font(.app(size: 15, weight: .bold)).foregroundColor(p.b800).lineLimit(1)
                        Text(colNote(c, c.items.count, c.owner)).font(.app(size: 13)).foregroundColor(p.b600).lineLimit(1)
                    }
                    .lead()
                    Glyph(Li.forward, 16, p.b600)
                }
                .padding(.horizontal, 14).padding(.vertical, 10).contentShape(Rectangle())
            }
            .buttonStyle(Pressable())
        }
    }

    private func colNote(_ c: LibCollection, _ n: Int, _ by: String) -> String {
        [Lib.itemsWord(n), c.isPublic ? (c.mine ? "تظهر لكلّ الأعضاء" : by) : ""].filter { !$0.isEmpty }.joined(separator: " · ")
    }

    @ViewBuilder
    private var collectionsTab: some View {
        let mine = (cols ?? []).filter(\.mine), shared = (cols ?? []).filter { !$0.mine }
        OutlineButton(label: "＋ مجموعةٌ جديدة") {
            answer = ""
            ask = Ask(title: "اسم المجموعة الجديدة") { create($0) }
        }
        .padding(.bottom, 20)
        if mine.isEmpty { BlankCard(text: "اجمع ما تحبّ في مجموعةٍ باسمٍ تختاره — وردَك، أو دروساً تسمعها متتابعة — وأضف إليها من قائمة «⋯».") }
        else { folders(mine) }
        if !shared.isEmpty {
            h2("مجموعاتٌ رتّبها المشرفون").padding(.top, 20)
            folders(shared).padding(.top, 8)
        }
    }

    @ViewBuilder
    private func collectionPage(_ id: String) -> some View {
        backTo("مجموعاتي")
        if let c = cols?.first(where: { $0.id == id }) {
            let list = (order ?? c.items).compactMap { x in items.first { $0.id == x } }
            let audios = list.filter { $0.kind == "audio" }
            HStack(alignment: .top) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(c.name).font(.display(size: 20)).foregroundColor(p.b800)
                    Text(colNote(c, list.count, "رتّبها \(c.owner)")).font(.app(size: 13)).foregroundColor(p.b600)
                }
                .lead()
                if c.mine { colMenu(c) }
            }
            if list.isEmpty {
                BlankCard(text: "المجموعةُ خالية — افتح المكتبة، ومن قائمة «⋯» في أيّ مادّةٍ اختر «أضف إلى مجموعة».").padding(.top, 16)
            } else {
                HStack(spacing: 8) {
                    if !audios.isEmpty {
                        SolidButton(label: audios.count > 1 ? "شغّلها متتابعة" : "شغّل", mark: Li.play, height: 48, wide: true) {
                            audio.play(audios.first(where: Lib.started) ?? audios.first { !Lib.done($0) } ?? audios[0], audios, name: c.name, at: 0)
                        }
                    }
                    if c.mine, list.count > 1 {
                        OutlineButton(label: order == nil ? "رتّبها" : "تمّ الترتيب", wide: false) {
                            if let o = order { order = nil; change(id, ["items": o]) } else { order = list.map(\.id) }
                        }
                    }
                }
                .padding(.top, 16)
                if order != nil { sorter(list).padding(.top, 16) } else {
                    rows(list.map(Lib.single), c.mine ? Extra(label: "أخرجها من المجموعة", bad: true) { change(id, ["remove": $0.id]) } : nil)
                        .padding(.top, 16)
                }
            }
        } else if cols != nil, repo.library != nil {
            BlankCard(text: "لم تُوجد هذه المجموعة — لعلّها حُذفت.").padding(.top, 12)
        } else { waiting.padding(.top, 12) }
    }

    private func colMenu(_ c: LibCollection) -> some View {
        Menu {
            Button("غيّر اسمها") {
                answer = c.name
                ask = Ask(title: "اسم المجموعة") { n in
                    let t = n.trimmingCharacters(in: .whitespacesAndNewlines)
                    if t.count >= 2, t != c.name { change(c.id, ["name": t]) }
                }
            }
            Button("احذف المجموعة…", role: .destructive) {
                confirm = Confirm(title: "حذف مجموعة «\(c.name)»؟ (موادُّها تبقى في المكتبة)", yes: "حذف") {
                    Task {
                        do {
                            _ = try await Net.send("DELETE", "/api/library/collections/\(c.id)")
                            pop()
                            await loadCols()
                        } catch { Toast.show(Net.message(error)) }
                    }
                }
            }
            if isAdmin { Button(c.isPublic ? "أخفها عن الأعضاء" : "أظهرها لكلّ الأعضاء") { change(c.id, ["public": !c.isPublic]) } }
        } label: { dots }
            .accessibilityLabel("المزيد: \(c.name)")
    }

    private func sorter(_ list: [LibItem]) -> some View {
        RowPanel(items: list) { it in
            let i = list.firstIndex { $0.id == it.id } ?? 0
            HStack(spacing: 8) {
                Text(arNum(i + 1)).font(.app(size: 13)).foregroundColor(p.b600).frame(width: 24)
                Text(it.title).font(.app(size: 15, weight: .bold)).foregroundColor(p.b800).lineLimit(1).lead()
                GlyphButton(Ic.up, "ارفع: \(it.title)") { order?.swapAt(i, i - 1) }.disabled(i == 0).opacity(i == 0 ? 0.3 : 1)
                GlyphButton(Ic.down, "أنزل: \(it.title)") { order?.swapAt(i, i + 1) }.disabled(i == list.count - 1).opacity(i == list.count - 1 ? 0.3 : 1)
            }
            .padding(.leading, 14).padding(.trailing, 6).frame(minHeight: 56)
        }
    }
}

/// أسئلةُ المكتبة: حذفٌ، وتأكيد، واسمٌ يُكتب.
private struct LibDialogs: ViewModifier {
    @Binding var removing: LibItem?
    @Binding var confirm: LibraryView.Confirm?
    @Binding var ask: LibraryView.Ask?
    @Binding var answer: String
    let remove: (LibItem) -> Void

    func body(content: Content) -> some View {
        content
            .confirmationDialog(removing.map { "حذف «\($0.title)» من المكتبة نهائياً؟" } ?? "",
                                isPresented: Binding(get: { removing != nil }, set: { if !$0 { removing = nil } }), titleVisibility: .visible) {
                Button("نعم، احذف", role: .destructive) { if let it = removing { remove(it) } }
                Button("إلغاء", role: .cancel) {}
            }
            .confirmationDialog(confirm?.title ?? "", isPresented: Binding(get: { confirm != nil }, set: { if !$0 { confirm = nil } }),
                                titleVisibility: .visible) {
                Button(confirm?.yes ?? "نعم", role: .destructive) { confirm?.run() }
                Button("إلغاء", role: .cancel) {}
            }
            .alert(ask?.title ?? "", isPresented: Binding(get: { ask != nil }, set: { if !$0 { ask = nil } })) {
                TextField("الاسم", text: $answer)
                Button("حفظ") { ask?.run(answer) }
                Button("إلغاء", role: .cancel) {}
            }
    }
}

/// بحثُ الآيات — في الخادم، بعد لحظةٍ من آخر حرف.
@MainActor
final class AyahSearch: ObservableObject {
    struct Hit: Identifiable { let item: String; let title: String; let ayah: Int; let text: String; var id: String { "\(item)-\(ayah)" } }

    @Published var q = "" { didSet { if q != oldValue { ask() } } }
    @Published private(set) var hits: [Hit] = []
    @Published private(set) var total = 0
    @Published private(set) var asked = ""
    @Published private(set) var error = ""
    private var task: Task<Void, Never>?

    var term: String { q.trimmingCharacters(in: .whitespaces) }

    private func ask() {
        task?.cancel()
        let t = term
        guard t.count >= 2 else { asked = ""; return }
        task = Task {
            try? await Task.sleep(nanoseconds: 350_000_000)
            if Task.isCancelled { return }
            var next: [Hit] = [], n = 0, why = ""
            do {
                let o = try await Net.get("/api/library/quran-search?q=" + (t.addingPercentEncoding(withAllowedCharacters: .alphanumerics) ?? ""))
                next = o.arr("results").map { Hit(item: $0.str("id"), title: $0.str("title"), ayah: $0.int("ayah"), text: $0.str("text")) }
                n = o.int("total")
            } catch { why = Net.message(error) }
            if Task.isCancelled { return }
            hits = next
            total = n
            error = why
            asked = t
        }
    }
}

/// «أضف إلى مجموعة».
struct CollectionSheet: View {
    @Environment(\.palette) private var p
    let item: LibItem
    @State var cols: [LibCollection]
    let changed: ([LibCollection]) -> Void
    @State private var name = ""
    @State private var busy = false

    var body: some View {
        let mine = cols.filter(\.mine)
        SheetBox(title: "أضف إلى مجموعة") {
            Text("«\(item.title)»").font(.app(size: 14)).foregroundColor(p.b600).padding(.bottom, 12)
            if !mine.isEmpty { RowPanel(items: mine) { row($0) }.padding(.bottom, 16) }
            HStack(spacing: 8) {
                Field(hint: "اسم مجموعةٍ جديدة", text: $name, max: 80)
                SolidButton(label: "＋ أنشئ", height: 48, busy: busy) { create() }
            }
        }
    }

    private func row(_ c: LibCollection) -> some View {
        let on = c.items.contains(item.id)
        return Button { run { _ = try await Net.send("PATCH", "/api/library/collections/\(c.id)", [on ? "remove" : "add": item.id]) } } label: {
            HStack(spacing: 12) {
                Glyph(Li.folder, 20, p.b600)
                Text(c.name).font(.app(size: 15, weight: .bold)).foregroundColor(p.b800).lineLimit(1).lead()
                Text(arNum(c.items.count)).font(.app(size: 13)).foregroundColor(p.b600)
                RoundedRectangle(cornerRadius: 6).fill(on ? p.primary : .clear)
                    .overlay(RoundedRectangle(cornerRadius: 6).stroke(on ? p.primary : p.b200, lineWidth: 1))
                    .overlay { if on { Glyph(Li.check, 16, p.onPrimary) } }
                    .frame(width: 24, height: 24)
            }
            .padding(.horizontal, 14).frame(minHeight: 52).contentShape(Rectangle())
        }
        .buttonStyle(Pressable())
        .disabled(busy)
        .accessibilityAddTraits(on ? .isSelected : [])
    }

    private func create() {
        let n = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard n.count >= 2 else { return Toast.show("اكتب اسم المجموعة") }
        run {
            let o = try await Net.send("POST", "/api/library/collections", ["name": n])
            name = ""
            let id = o.str("id")
            if !id.isEmpty { _ = try await Net.send("PATCH", "/api/library/collections/\(id)", ["add": item.id]) }
        }
    }

    private func run(_ work: @escaping () async throws -> Void) {
        busy = true
        Task {
            defer { busy = false }
            do {
                try await work()
                let o = try await Net.get("/api/library/collections")
                if let l = LibCollection.list(o) { cols = l; changed(l) }
            } catch { Toast.show(Net.message(error)) }
        }
    }
}
