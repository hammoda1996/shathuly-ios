import PDFKit
import SwiftUI

// MARK: - النموذج (`/api/library/<id>`) — كـ`BookScreen.kt`

struct BookItem {
    let id: String
    let title: String
    let author: String
    let category: String
    let description: String
    let kind: String
    let fileUrl: String
    let linkUrl: String
    let cover: String
    let favorite: Bool
    let page: Int
    let seconds: Int
    let body: String
    let textTitle: String
    let textBody: String
    let quranSura: Int
    let prevId: String
    let prevTitle: String
    let nextId: String
    let nextTitle: String
    let canManage: Bool
    var hits: Int = 0
    var textId: String = ""
    var followMarks: String = ""
    var followWords: String = ""
    var duration: Int = 0
    var thumb: String = ""
    var pct: Double = 0

    /// سطرُ المكتبة لمادّةٍ لم تصل القائمةُ بها بعد.
    var row: LibItem {
        LibItem(id: id, title: title, author: author, category: category, description: description, kind: kind,
                linkUrl: linkUrl, fileUrl: fileUrl, cover: cover, size: 0, hits: hits, createdAt: nil, favorite: favorite,
                page: page, seconds: seconds, progressAt: nil, quranSura: quranSura, hasText: !textBody.isEmpty,
                canManage: canManage, textId: textId, duration: duration, thumb: thumb,
                broadcast: fileUrl.hasPrefix("/api/uploads/dars-"), pct: pct)
    }

    static func parse(_ o: JSON) -> BookItem {
        let kind = o.str("kind").isEmpty ? "pdf" : o.str("kind")
        return BookItem(
            id: o.str("id"), title: o.str("title"), author: o.str("author"), category: o.str("category"),
            description: o.str("description"), kind: kind, fileUrl: o.str("file_url"),
            linkUrl: o.str("link_url"), cover: o.str("cover_url"), favorite: o.bool("favorite"),
            page: o.int("progress_page"), seconds: o.int("progress_seconds"), body: o.str("body"),
            textTitle: o.str("text_title"), textBody: o.str("text_body"),
            quranSura: o.isNull("quran_sura") ? 0 : o.int("quran_sura"),
            prevId: o.obj("quran_prev")?.str("id") ?? "", prevTitle: o.obj("quran_prev")?.str("title") ?? "",
            nextId: o.obj("quran_next")?.str("id") ?? "", nextTitle: o.obj("quran_next")?.str("title") ?? "",
            canManage: o.bool("can_manage"), hits: o.int("hits"), textId: o.str("text_id"),
            followMarks: o.isNull("follow_marks") ? "" : o.str("follow_marks"),
            followWords: o.isNull("follow_words") ? "" : o.str("follow_words"),
            duration: o.int("duration_seconds"), thumb: o.str("thumb_url"),
            pct: (o["progress_pct"] as? NSNumber)?.doubleValue ?? 0
        )
    }
}

/// أين وقف — يُحفظ في الخادم (`/api/library/<id>/progress`).
enum ReadProgress {
    static func save(_ id: String, page: Int = 0, seconds: Int = 0) async {
        _ = try? await Net.send("PUT", "/api/library/\(id)/progress", ["page": page, "seconds": seconds])
    }
}

/// الكتبُ المحمَّلة في الجهاز — تُقرأ بلا شبكة.
enum LocalFiles {
    static var dir: URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        let d = base.appendingPathComponent("library", isDirectory: true)
        try? FileManager.default.createDirectory(at: d, withIntermediateDirectories: true)
        return d
    }

    static func file(_ id: String, ext: String) -> URL { dir.appendingPathComponent("\(id).\(ext)") }

    static func has(_ id: String, ext: String) -> Bool {
        FileManager.default.fileExists(atPath: file(id, ext: ext).path)
    }

    static func remove(_ id: String, ext: String) {
        try? FileManager.default.removeItem(at: file(id, ext: ext))
    }

    /// تنزيلُ الملفّ بجلسة الموقع — ثمّ يُنقل إلى موضعه.
    static func fetch(_ id: String, from path: String, ext: String) async throws -> URL {
        guard let url = absURL(path) else { throw ApiError(code: 0, message: "لا رابطَ للملفّ") }
        var req = URLRequest(url: url)
        req.timeoutInterval = 120
        if let c = await Api.cookie() { req.setValue(c, forHTTPHeaderField: "Cookie") }
        let (tmp, resp) = try await URLSession.shared.download(for: req)
        let code = (resp as? HTTPURLResponse)?.statusCode ?? 0
        guard (200..<300).contains(code) else { throw ApiError(code: code, message: "تعذّر تنزيل الملفّ") }
        let dest = file(id, ext: ext)
        try? FileManager.default.removeItem(at: dest)
        try FileManager.default.moveItem(at: tmp, to: dest)
        return dest
    }
}

// MARK: - قارئ PDF

/// ما تطلبه الصفحةُ من قارئ الكتاب: الذهابُ إلى صفحة.
final class PDFControl {
    fileprivate weak var view: PDFView?
    func go(_ n: Int) {
        guard let v = view, let doc = v.document, doc.pageCount > 0, let page = doc.page(at: min(max(1, n), doc.pageCount) - 1) else { return }
        v.go(to: page)
    }
}

struct PDFReader: UIViewRepresentable {
    let url: URL
    let startPage: Int
    var control: PDFControl? = nil
    let onPage: (Int, Int) -> Void

    func makeCoordinator() -> Coordinator { Coordinator(onPage: onPage) }

    func makeUIView(context: Context) -> PDFView {
        let v = PDFView()
        v.autoScales = true
        v.displayMode = .singlePageContinuous
        v.displayDirection = .vertical
        v.backgroundColor = .secondarySystemBackground
        control?.view = v
        if let doc = PDFDocument(url: url) {
            v.document = doc
            if startPage > 1, let page = doc.page(at: min(startPage, doc.pageCount) - 1) {
                DispatchQueue.main.async { v.go(to: page) }
            }
            context.coordinator.view = v
            NotificationCenter.default.addObserver(
                context.coordinator, selector: #selector(Coordinator.changed),
                name: .PDFViewPageChanged, object: v
            )
            DispatchQueue.main.async { context.coordinator.changed() }
        }
        return v
    }

    func updateUIView(_ uiView: PDFView, context: Context) {}

    final class Coordinator: NSObject {
        weak var view: PDFView?
        let onPage: (Int, Int) -> Void
        init(onPage: @escaping (Int, Int) -> Void) { self.onPage = onPage }

        @objc func changed() {
            guard let v = view, let doc = v.document, let page = v.currentPage else { return }
            onPage(doc.index(for: page) + 1, doc.pageCount)
        }
    }
}

// MARK: - الشاشة

/// صفحةُ المادّة أصليّةً — كـ`BookScreen.kt`: التسجيلُ صفحةُ الاستماع (`AudioPage`)، والنصُّ في
/// قارئه، والكتابُ يُقرأ ويُحمَّل، والمقطعُ يُشاهد في مكانه. ويُحفظ أين وقف.
struct BookView: View {
    @EnvironmentObject private var shell: Shell
    @EnvironmentObject private var repo: Repo
    @Environment(\.palette) private var p
    @Environment(\.openURL) private var openURL
    @ObservedObject private var audio = Audio.shared
    let itemId: String

    /// موضعٌ يُفتح عنده (من علامةٍ في «مكتبتي»).
    static var jump: (id: String, at: Double)?

    @State private var item: BookItem?
    @State private var error = ""
    @State private var pdfURL: URL?
    @State private var downloading = false
    @State private var page = 0
    @State private var pages = 0
    @State private var full = false
    @State private var textSize = ReaderPref.size
    @State private var articleCache = MushafCache()
    @State private var savedPage = 0
    @State private var formats: [LibItem] = []
    @State private var series: LibEntry?
    @State private var marks: FollowMarks?
    @State private var first: Double = 0
    @State private var heard = false
    @State private var marking = false
    @State private var pdf = PDFControl()
    @ObservedObject private var saved = Saved.shared

    private var known: LibItem? { repo.library?.items.first { $0.id == itemId } }
    private var row: LibItem? { known ?? item?.row }

    var body: some View {
        content
            .task(id: itemId) { await open() }
            .task(id: itemId) {
                await repo.refreshLibraryIfStale()
                relate()
            }
            .onChange(of: repo.library?.items.count) { _ in relate() }
            .onChange(of: item?.kind) { _ in plain() }
            .onChange(of: audio.itemId) { now in follow(now) }
            .onDisappear {
                keepPage()
                if full { shell.setImmersive(false) }
                shell.bare = false
            }
            .sheet(isPresented: $marking) {
                BookmarkSheet(itemId: itemId, page: max(1, page)) { m in pdf.go(m.page) }
                    .environment(\.palette, p)
                    .presentationDetents([.medium, .large])
            }
    }

    @ViewBuilder
    private var content: some View {
        if let item, item.id == itemId, item.kind == "audio", !item.fileUrl.isEmpty, let row {
            AudioPage(item: row, text: item.textBody, textTitle: item.textTitle, textId: item.textId, marks: marks,
                      formats: formats, series: series, first: first)
                .id(itemId)
        } else if let item, item.id == itemId, item.kind == "text", item.quranSura == 0, let row {
            TextPage(item: row, text: item.body, formats: formats, start: first)
                .id(itemId)
        } else if full, let pdfURL {
            fullBook(pdfURL)
        } else if let pdfURL, item == nil || item?.kind == "pdf" {
            book(pdfURL)
        } else {
            page0
        }
    }

    // MARK: الكتاب

    private func fullBook(_ url: URL) -> some View {
        ZStack(alignment: .topLeading) {
            PDFReader(url: url, startPage: max(page, 1), control: pdf) { n, all in pageChanged(n, all) }
                .ignoresSafeArea()
            Button { setFull(false) } label: {
                Glyph(Ic.close, 18, .white)
                    .frame(width: 44, height: 44)
                    .background(Circle().fill(Color.black.opacity(0.55)))
            }
            .accessibilityLabel("الخروج من ملء الشاشة")
            .padding(14)
        }
    }

    private func book(_ url: URL) -> some View {
        VStack(spacing: 0) {
            VStack(spacing: 8) {
                HStack(spacing: 6) {
                    GlyphButton(Li.back, "رجوع", box: 36, color: p.b600) { shell.back() }
                    VStack(alignment: .leading, spacing: 1) {
                        Text(row?.title ?? "الكتاب").font(.display(size: 14)).foregroundColor(p.b800).lineLimit(1)
                        if let a = row?.author, !a.isEmpty { Text(a).font(.app(size: 11)).foregroundColor(p.b500).lineLimit(1) }
                    }
                    .lead()
                    GlyphButton(Li.mark, "العلامات", size: 18, box: 36, bg: p.b50, radius: 10) { marking = true }
                    GlyphButton(Li.maximize, "ملء الشاشة", size: 18, box: 36, bg: p.b50, radius: 10) { setFull(true) }
                    keepButton
                }
                .padding(.horizontal, 12).padding(.vertical, 10)
                .flat()
                if formats.count > 1 { FormatTabs(formats: formats, current: itemId).padding(.horizontal, 6) }
            }
            .padding(.horizontal, 10).padding(.top, 10).padding(.bottom, 8)
            PDFReader(url: url, startPage: first >= 1 ? Int(first) : max(item?.page ?? 0, known?.page ?? 0, Int(Keep.num("lib_page_" + itemId)), 1),
                      control: pdf) { n, all in pageChanged(n, all) }
                .overlay(alignment: .bottom) {
                    if pages > 0 {
                        Text("صفحة \(arNum(page)) من \(arNum(pages))").font(.app(size: 12, weight: .bold)).foregroundColor(.white)
                            .padding(.horizontal, 16).padding(.vertical, 8)
                            .background(Capsule().fill(Color(hex: 0x1F2937, alpha: 0.8)))
                            .padding(.bottom, 16)
                            .allowsHitTesting(false)
                    }
                }
        }
        .background(PageBg())
    }

    /// يُفتح الكتابُ من ملفٍّ مؤقّتٍ في الجهاز — و«محمّل» تُبقيه ليُقرأ بلا شبكة.
    @ViewBuilder
    private var keepButton: some View {
        if let row {
            let has = LocalFiles.has(row.id, ext: "pdf")
            Button {
                if has { saved.remove(row); Toast.show("حُذف من الجهاز") } else {
                    Task { let why = await saved.fetch(row); Toast.show(why.isEmpty ? "حُمّل — يُقرأ الآن بلا شبكة" : why) }
                }
            } label: {
                Text(saved.running[row.id].map { "\(arNum($0))٪" } ?? (has ? "✓ محمّل" : "تنزيل"))
                    .font(.app(size: 11.5, weight: .bold)).foregroundColor(has ? p.b700 : p.onPrimary)
                    .padding(.horizontal, 12).frame(height: 36)
                    .background(RoundedRectangle(cornerRadius: 10).fill(has ? p.b50 : p.primary))
                    .tapArea(4)
            }
            .buttonStyle(Pressable())
            .accessibilityLabel(has ? "محمّلٌ في الجهاز — اضغط لحذفه منه" : "تنزيلٌ للقراءة بلا شبكة")
        }
    }

    // MARK: ما سوى ذلك: سورةٌ، ومقطعٌ أو رابط، وانتظار

    private var page0: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                HStack {
                    Button { shell.back() } label: {
                        HStack(spacing: 4) {
                            Glyph(Li.back, 20)
                            Text(series.map { "حلقات «\($0.title)» (\(Lib.episodes($0.items.count)))" } ?? "المكتبة")
                                .font(.app(size: 14, weight: .bold)).foregroundColor(p.b700).lineLimit(1)
                        }
                        .frame(minHeight: 44).contentShape(Rectangle())
                    }
                    .buttonStyle(Pressable())
                    Spacer(minLength: 0)
                    if item?.kind == "text" { SizeButtons(size: $textSize) }
                }
                if let item, item.id == itemId, item.kind == "text" {
                    sura(item)
                    suraNav(item)
                } else if let row, row.kind == "link" {
                    VideoPage(item: row, formats: formats).id(itemId)
                } else {
                    waiting
                }
            }
            .padding(.horizontal, 16).padding(.top, 8).padding(.bottom, 28)
            .frame(maxWidth: 720).frame(maxWidth: .infinity)
        }
        .background(PageBg())
    }

    @ViewBuilder
    private var waiting: some View {
        if let row {
            HStack(spacing: 12) {
                if row.kind == "pdf" { BookCover(item: row, width: 48, plain: true) }
                VStack(alignment: .leading, spacing: 2) {
                    Text(row.title).font(.display(size: 18)).foregroundColor(p.b800)
                    if !row.author.isEmpty { Text(row.author).font(.app(size: 14)).foregroundColor(p.b600) }
                }
                .lead()
            }
        }
        if error.isEmpty {
            let n = saved.running[itemId]
            Text(downloading ? "جارٍ تنزيل الكتاب…" + (n.map { " \(arNum($0))٪" } ?? "") : "جارٍ الجلب…")
                .font(.app(size: 13)).foregroundColor(p.b700)
                .frame(maxWidth: .infinity).padding(12)
                .background(RoundedRectangle(cornerRadius: 12).fill(p.b50))
        } else {
            FormNote(text: error)
            SolidButton(label: "حاول مرّةً أخرى") { Task { error = ""; await open() } }
        }
    }

    private func sura(_ item: BookItem) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(item.title)
                .font(.display(size: textSize * 1.45, weight: .bold)).foregroundColor(p.b800)
                .fixedSize(horizontal: false, vertical: true)
            LinearGradient(colors: [.clear, p.b200, .clear], startPoint: .leading, endPoint: .trailing)
                .frame(height: 1)
                .padding(.top, 16).padding(.bottom, 28)
            let paras = articleCache.paragraphs(item.body, id: item.id, size: textSize, quran: item.quranSura > 0)
            ForEach(Array(paras.enumerated()), id: \.offset) { _, para in
                Text(para)
                    .foregroundColor(p.b800)
                    .fixedSize(horizontal: false, vertical: true)
                    .textSelection(.enabled)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.bottom, 16)
            }
            Text("❊").font(.app(size: textSize * 0.8)).foregroundColor(p.b300)
                .frame(maxWidth: .infinity)
                .padding(.top, 24)
        }
        .padding(.horizontal, 4)
    }

    private func suraNav(_ item: BookItem) -> some View {
        HStack(spacing: 8) {
            if !item.prevId.isEmpty {
                WideButton(label: "› " + item.prevTitle, secondary: true) { shell.replace("/library/\(item.prevId)") }
            }
            if !item.nextId.isEmpty {
                WideButton(label: item.nextTitle + " ‹", secondary: true) { shell.replace("/library/\(item.nextId)") }
            }
        }
    }

    // MARK: الأفعال

    private func relate() {
        let all = repo.library?.items ?? []
        formats = Lib.formats(of: itemId, in: all)
        series = Lib.series(of: itemId, in: all)
    }

    /// صفحةُ الاستماع بلا الشريط الأعلى ولا المشغّل المصغّر.
    private func plain() { shell.bare = item?.kind == "audio" }

    /// انتقل المشغّلُ إلى الحلقة التالية وهذه صفحتُه — فتنتقل معه.
    private func follow(_ now: String) {
        let was = heard
        heard = now == itemId
        if was, !now.isEmpty, now != itemId, audio.queue.contains(where: { $0.id == itemId }) { shell.replace("/library/" + now) }
    }

    private func open() async {
        if let old = item, old.id != itemId {
            keepPage(old.id)
            item = nil
            marks = nil
            pdfURL = nil
            page = 0
            pages = 0
        }
        error = ""
        first = 0
        if let j = BookView.jump, j.id == itemId { first = j.at }
        BookView.jump = nil
        heard = audio.isMine(itemId)
        relate()
        if let k = known, k.kind != "audio" { repo.opened(itemId) }
        /* ما فُتح من قبلُ يُعرض من الجهاز في الحال ولو بلا شبكة */
        if let d = repo.store.doc("item-" + itemId), let o = (try? JSONSerialization.jsonObject(with: d.0)) as? JSON {
            take(BookItem.parse(o))
        }
        if known?.kind == "pdf", let k = known { await openPDF(k) }
        await load()
    }

    private func take(_ b: BookItem) {
        item = b
        if savedPage == 0 { savedPage = b.page }
        if b.kind == "audio", !b.textBody.isEmpty {
            if let m = marks, m.itemId == b.id, m.blocks == TextBlock.parse(b.textBody).map(\.text) {
                m.setShared(b.followMarks)
                m.setWords(b.followWords)
                m.canManage = b.canManage
            } else {
                let m = FollowMarks(itemId: b.id, paras: TextBlock.parse(b.textBody), raw: b.followMarks, words: b.followWords)
                m.canManage = b.canManage
                marks = m
            }
        }
        plain()
    }

    private func load() async {
        if Demo.on {
            take(BookItem.parse(itemId == Demo.audioId ? Demo.audio() : Demo.book()))
            return
        }
        let id = itemId
        do {
            let o = try await Net.get("/api/library/\(id)")
            guard id == itemId, !Task.isCancelled else { return }
            guard let it = o.obj("item") else { throw ApiError(code: 404, message: "المادة غير موجودة") }
            let b = BookItem.parse(it)
            if let d = try? JSONSerialization.data(withJSONObject: it) { repo.store.saveDoc("item-" + id, d) }
            if known == nil && b.kind != "audio" { repo.opened(id) }
            take(b)
            error = ""
            if b.kind == "pdf" && pdfURL == nil { await openPDF(known ?? b.row) }
        } catch {
            if Task.isCancelled || id != itemId { return }
            if item == nil && pdfURL == nil {
                if LocalFiles.has(id, ext: "pdf") { pdfURL = LocalFiles.file(id, ext: "pdf") } else { self.error = Net.message(error) }
            }
        }
    }

    private func openPDF(_ it: LibItem) async {
        if LocalFiles.has(it.id, ext: "pdf") {
            pdfURL = LocalFiles.file(it.id, ext: "pdf")
            return
        }
        let tmp = FileManager.default.temporaryDirectory.appendingPathComponent("book-\(it.id).pdf")
        if FileManager.default.fileExists(atPath: tmp.path) { pdfURL = tmp; return }
        if downloading || Demo.on { return }
        downloading = true
        defer { downloading = false }
        do {
            let got = try await LocalFiles.fetch(it.id, from: it.fileUrl, ext: "pdf")
            /* قراءةٌ لا تحميل: يُنقل إلى المؤقّت، و«تنزيل» هي التي تُبقيه */
            try? FileManager.default.removeItem(at: tmp)
            try FileManager.default.moveItem(at: got, to: tmp)
            if it.id == itemId { pdfURL = tmp; error = "" }
        } catch {
            if it.id == itemId, !Task.isCancelled { self.error = Net.message(error) }
        }
    }

    private func pageChanged(_ n: Int, _ all: Int) {
        page = n
        pages = all
        Keep.put("lib_page_" + itemId, "\(n)")
        if abs(n - savedPage) >= 3 { keepPage() }
    }

    private func keepPage(_ of: String? = nil) {
        let id = of ?? itemId, n = page
        guard n > 1, n != savedPage else { return }
        savedPage = n
        repo.patchItem(id) { $0.page = n; $0.progressAt = Date() }
        if !Demo.on { Task { await ReadProgress.save(id, page: n) } }
    }

    private func setFull(_ on: Bool) {
        full = on
        first = 0
        shell.setImmersive(on)
    }
}

// MARK: - قارئُ النصّ (غيرِ القرآن)

/// النصُّ وحدَه: رأسٌ يختفي مع القراءة، وخطٌّ ذهبيٌّ لما بلغه، ويُستأنف من حيث وقف.
struct TextPage: View {
    @EnvironmentObject private var shell: Shell
    @EnvironmentObject private var repo: Repo
    @Environment(\.palette) private var p
    @ObservedObject private var audio = Audio.shared
    let item: LibItem
    let text: String
    let formats: [LibItem]
    let start: Double
    @State private var size = ReaderPref.size
    @State private var blocks: [TextBlock] = []
    @State private var bar = true
    @State private var lastY: CGFloat = 0
    @State private var at: Double = 0
    @State private var told: Double = 0
    @State private var turn = 0
    @State private var marking = false
    @State private var control = ReaderControl()

    private var from: Double {
        if start > 0 { return start }
        let local = Keep.num("read_pos_" + item.id)
        let v = local > 0.01 ? local : Lib.pct(item)
        return v >= Lib.doneAt ? 0 : v
    }

    /// تسجيلُ هذا النصّ إن كان يعمل الآن.
    private var heard: LibItem? {
        guard let t = audio.track, t.textId == item.id || formats.contains(where: { $0.id == t.id }) else { return nil }
        return t
    }

    var body: some View {
        ZStack(alignment: .top) {
            if blocks.isEmpty {
                Text("لا نصَّ في هذه المادّة.").font(.app(size: 15)).foregroundColor(p.b400).frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                GeometryReader { g in
                    FollowReader(id: item.id, blocks: blocks, size: size, side: max(16, (g.size.width - 720) / 2), top: 74, bottom: 64,
                                 header: AnyView(top.environment(\.palette, p).environmentObject(shell).environment(\.layoutDirection, .rightToLeft)),
                                 footer: AnyView(Text("❊").font(.app(size: size * 0.8)).foregroundColor(p.b300).frame(maxWidth: .infinity).padding(.top, 22)),
                                 start: from, control: control,
                                 onScroll: { r, y in scrolled(r, y) })
                }
            }
            if bar { tools.transition(.move(edge: .top)) }
            GeometryReader { g in
                p.gold500.frame(width: g.size.width * at)
            }
            .frame(height: 2)
            .accessibilityHidden(true)
        }
        .clipped()
        .background(PageBg())
        .onAppear { blocks = TextBlock.parse(text); told = Lib.pct(item) }
        .onChange(of: text) { t in blocks = TextBlock.parse(t) }
        .onDisappear { tell() }
        .sheet(isPresented: $marking) {
            BookmarkSheet(itemId: item.id, pct: control.ratio) { m in control.go(m.pct) }
                .environment(\.palette, p)
                .presentationDetents([.medium, .large])
        }
    }

    private var tools: some View {
        HStack(spacing: 6) {
            GlyphButton(Li.back, "المكتبة", box: 40) { shell.back() }
            Text(item.title).font(.app(size: 12, weight: .bold)).foregroundColor(p.b600).lineLimit(1).frame(maxWidth: .infinity)
            Button { marking = true } label: {
                HStack(spacing: 4) {
                    Glyph(Li.mark, 16)
                    Text("علامة").font(.app(size: 12, weight: .bold)).foregroundColor(p.b700)
                }
                .padding(.horizontal, 8).frame(height: 38)
                .background(RoundedRectangle(cornerRadius: 8).fill(p.b50))
            }
            .buttonStyle(Pressable())
            .accessibilityLabel("العلامات")
            letter(-1, 12, "تصغير الخطّ")
            letter(1, 18, "تكبير الخطّ")
        }
        .padding(.horizontal, 16)
        .frame(height: 54)
        .background(p.surface)
    }

    private func letter(_ d: Int, _ s: CGFloat, _ label: String) -> some View {
        let next = ReaderPref.step(size, d)
        return Button { size = next; ReaderPref.size = next } label: {
            Text("أ").font(.app(size: s, weight: .bold)).foregroundColor(p.b700)
                .frame(width: 40, height: 38)
                .background(RoundedRectangle(cornerRadius: 10).fill(p.b50))
        }
        .buttonStyle(Pressable())
        .disabled(next == size)
        .opacity(next == size ? 0.4 : 1)
        .accessibilityLabel(label)
    }

    private var top: some View {
        VStack(alignment: .leading, spacing: 0) {
            if formats.count > 1 { FormatTabs(formats: formats, current: item.id).padding(.bottom, 8) }
            if let heard {
                Button { shell.replace("/library/" + heard.id) } label: {
                    HStack(spacing: 8) {
                        Glyph(Li.wave, 20, p.b800)
                        Text("التسجيل يعمل — افتح النصَّ يتبعه").font(.app(size: 14, weight: .bold)).foregroundColor(p.b800)
                    }
                    .frame(maxWidth: .infinity, minHeight: 44)
                    .flat(p.gold500.opacity(0.1), radius: 12, line: p.gold500.opacity(0.5))
                }
                .buttonStyle(Pressable())
            }
            Text(item.title).font(.display(size: size * 1.45)).foregroundColor(p.b800)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.top, formats.count > 1 || heard != nil ? 20 : 0)
            if !item.author.isEmpty { Text(item.author).font(.app(size: size * 0.7)).foregroundColor(p.b400).padding(.top, 4) }
            Hr(color: p.b100).padding(.top, 16).padding(.bottom, 24)
        }
        .lead()
    }

    private func scrolled(_ r: Double, _ y: CGFloat) {
        if abs(r - at) > 0.002 { DispatchQueue.main.async { at = r } }
        Keep.put("read_pos_" + item.id, "\(r)")
        guard abs(y - lastY) > 6 else { return }
        let on = y < lastY || y < 80
        DispatchQueue.main.async {
            lastY = y
            if on != bar { withAnimation(.easeOut(duration: 0.2)) { bar = on } }
            turn += 1
            let my = turn
            DispatchQueue.main.asyncAfter(deadline: .now() + 2) { if my == turn { tell() } }
        }
    }

    /// يُحفظ في الخادم كم بلغ — ولا يرجع إلى الوراء.
    private func tell() {
        let r = at
        guard r >= 0.03, r >= told + 0.02 else { return }
        told = r >= Lib.doneAt ? 1 : r
        let v = told, id = item.id
        repo.patchItem(id) { $0.pct = v; $0.progressAt = Date() }
        if !Demo.on { Task { _ = try? await Net.send("PUT", "/api/library/\(id)/progress", ["pct": v]) } }
    }
}
