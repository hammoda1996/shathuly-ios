import AVFoundation
import MediaPlayer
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
            canManage: o.bool("can_manage")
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

// MARK: - المشغّل — واحدٌ للتطبيق كلّه، فيبقى الصوتُ إذا خرج من الصفحة

/// يُنادى على الخيط الرئيسيّ وحدَه (الواجهةُ ومراقبُ الوقت ومركزُ التحكّم كلُّها عليه).
final class Audio: ObservableObject {
    static let shared = Audio()

    @Published private(set) var itemId = ""
    @Published private(set) var title = ""
    @Published private(set) var playing = false
    @Published private(set) var current: Double = 0
    @Published private(set) var duration: Double = 0
    @Published private(set) var rate: Float = 1
    @Published private(set) var failed = ""
    /// الصفحةُ التي يُفتح منها — صفحةُ المادّة أو الدرسُ المباشر.
    @Published private(set) var page = ""
    /// بثٌّ مباشر: لا مدّةَ له ولا يُحفظ موضعُه.
    @Published private(set) var isLive = false

    private var player: AVPlayer?
    private var observer: Any?
    private var lastSaved: Double = 0
    private var lastBeat = Date.distantPast

    var active: Bool { player != nil }

    /// يفتح تسجيلاً (أو يُبقي الجاريَ إن كان هو نفسَه).
    func open(id: String, title: String, url: URL, from seconds: Int, cookie: String?,
              page: String = "", live: Bool = false) {
        if itemId == id, player != nil { return }
        stop()
        itemId = id
        self.title = title
        self.page = page.isEmpty ? "/library/\(id)" : page
        isLive = live
        failed = ""
        try? AVAudioSession.sharedInstance().setCategory(.playback, mode: .spokenAudio)
        try? AVAudioSession.sharedInstance().setActive(true)
        var options: [String: Any] = [:]
        if let cookie, !url.isFileURL { options["AVURLAssetHTTPHeaderFieldsKey"] = ["Cookie": cookie] }
        let asset = AVURLAsset(url: url, options: options)
        let p = AVPlayer(playerItem: AVPlayerItem(asset: asset))
        player = p
        if seconds > 5 { p.seek(to: CMTime(seconds: Double(seconds), preferredTimescale: 1)) }
        observer = p.addPeriodicTimeObserver(forInterval: CMTime(seconds: 0.5, preferredTimescale: 10), queue: .main) { [weak self] t in
            self?.tick(t)
        }
        remote()
    }

    func toggle() {
        guard let p = player else { return }
        if playing {
            p.pause()
            playing = false
            save()
        } else {
            p.playImmediately(atRate: rate)
            playing = true
        }
        info()
    }

    func skip(_ by: Double) {
        guard let p = player else { return }
        let to = max(0, min(duration > 0 ? duration : .greatestFiniteMagnitude, current + by))
        p.seek(to: CMTime(seconds: to, preferredTimescale: 10))
        current = to
    }

    func seek(_ to: Double) {
        player?.seek(to: CMTime(seconds: to, preferredTimescale: 10))
        current = to
    }

    func setRate(_ r: Float) {
        rate = r
        if playing { player?.rate = r }
        info()
    }

    func stop() {
        save()
        if let observer { player?.removeTimeObserver(observer) }
        observer = nil
        player?.pause()
        player = nil
        playing = false
        current = 0
        duration = 0
        itemId = ""
        title = ""
        page = ""
        isLive = false
        MPNowPlayingInfoCenter.default().nowPlayingInfo = nil
    }

    private func tick(_ t: CMTime) {
        guard let p = player else { return }
        current = t.seconds.isFinite ? t.seconds : 0
        if let d = p.currentItem?.duration.seconds, d.isFinite, d > 0 { duration = d }
        if p.currentItem?.status == .failed { failed = "تعذّر تشغيل التسجيل" }
        let nowPlaying = p.timeControlStatus == .playing
        if nowPlaying != playing && p.timeControlStatus != .waitingToPlayAtSpecifiedRate { playing = nowPlaying }
        if abs(current - lastSaved) > 20 { save() }
        /* حضورُ الدرس المباشر — نبضةٌ كلَّ دقيقةٍ ما دام يُسمع */
        if isLive && playing && Date().timeIntervalSince(lastBeat) > 60 {
            lastBeat = Date()
            Task { _ = try? await Net.send("POST", "/api/live/attend") }
        }
        info()
    }

    private func save() {
        guard !itemId.isEmpty, !isLive, current > 5 else { return }
        lastSaved = current
        let id = itemId, s = Int(current)
        Task { await ReadProgress.save(id, seconds: s) }
    }

    /// شاشةُ القفل ومركزُ التحكّم.
    private func info() {
        MPNowPlayingInfoCenter.default().nowPlayingInfo = [
            MPMediaItemPropertyTitle: title,
            MPMediaItemPropertyArtist: Site.name,
            MPMediaItemPropertyPlaybackDuration: duration,
            MPNowPlayingInfoPropertyElapsedPlaybackTime: current,
            MPNowPlayingInfoPropertyPlaybackRate: playing ? Double(rate) : 0,
        ]
    }

    private var remoteSet = false
    private func remote() {
        if remoteSet { return }
        remoteSet = true
        let c = MPRemoteCommandCenter.shared()
        c.playCommand.addTarget { [weak self] _ in
            DispatchQueue.main.async { if self?.playing == false { self?.toggle() } }
            return .success
        }
        c.pauseCommand.addTarget { [weak self] _ in
            DispatchQueue.main.async { if self?.playing == true { self?.toggle() } }
            return .success
        }
        c.skipForwardCommand.preferredIntervals = [30]
        c.skipForwardCommand.addTarget { [weak self] _ in
            DispatchQueue.main.async { self?.skip(30) }
            return .success
        }
        c.skipBackwardCommand.preferredIntervals = [10]
        c.skipBackwardCommand.addTarget { [weak self] _ in
            DispatchQueue.main.async { self?.skip(-10) }
            return .success
        }
    }

    static func clock(_ s: Double) -> String {
        guard s.isFinite, s >= 0 else { return "0:00" }
        let t = Int(s), h = t / 3600, m = (t % 3600) / 60, sec = t % 60
        return h > 0 ? String(format: "%d:%02d:%02d", h, m, sec) : String(format: "%d:%02d", m, sec)
    }
}

/// شريطٌ صغيرٌ فوق الشريط السفليّ ما دام تسجيلٌ يُسمع وصفحتُه غيرُ ظاهرة.
struct NowPlayingBar: View {
    @EnvironmentObject private var shell: Shell
    @ObservedObject private var audio = Audio.shared
    @Environment(\.palette) private var p

    var body: some View {
        HStack(spacing: 10) {
            Button { audio.toggle() } label: {
                Image(systemName: audio.playing ? "pause.fill" : "play.fill")
                    .foregroundColor(.white)
                    .frame(width: 34, height: 34)
                    .background(Circle().fill(p.primary))
            }
            Button { shell.go(audio.page) } label: {
                VStack(alignment: .leading, spacing: 1) {
                    Text((audio.isLive ? "🔴 " : "🎧 ") + audio.title).font(.system(size: 13, weight: .bold)).foregroundColor(p.b800).lineLimit(1)
                    Text(audio.isLive ? "الدرس المباشر" : "\(Audio.clock(audio.current)) / \(Audio.clock(audio.duration))")
                        .font(.system(size: 11)).foregroundColor(p.b500)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .buttonStyle(.plain)
            Button { audio.stop() } label: {
                Image(systemName: "xmark").font(.system(size: 13, weight: .bold)).foregroundColor(p.b400)
                    .frame(width: 30, height: 30)
            }
        }
        .padding(.horizontal, 12).padding(.vertical, 8)
        .background(p.surface)
        .overlay(alignment: .top) { Rectangle().fill(p.b100).frame(height: 0.5) }
    }
}

// MARK: - قارئ PDF

struct PDFReader: UIViewRepresentable {
    let url: URL
    let startPage: Int
    let onPage: (Int, Int) -> Void

    func makeCoordinator() -> Coordinator { Coordinator(onPage: onPage) }

    func makeUIView(context: Context) -> PDFView {
        let v = PDFView()
        v.autoScales = true
        v.displayMode = .singlePageContinuous
        v.displayDirection = .vertical
        v.backgroundColor = .secondarySystemBackground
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

/// صفحةُ المادّة أصليّةً — كـ`BookScreen.kt`: الكتابُ يُقرأ (ويُحمَّل للقراءة بلا شبكة)،
/// والتسجيلُ يُسمع (ويبقى إذا خرج من الصفحة)، والنصُّ يُقرأ، والرابطُ يُفتح.
/// ويُحفظ أين وقف، والمحفوظةُ والمشاركة.
struct BookView: View {
    @EnvironmentObject private var shell: Shell
    @Environment(\.palette) private var p
    @Environment(\.openURL) private var openURL
    @ObservedObject private var audio = Audio.shared
    let itemId: String

    @State private var item: BookItem?
    @State private var error = ""
    @State private var favorite = false
    @State private var pdfURL: URL?
    @State private var downloading = false
    @State private var page = 0
    @State private var pages = 0
    @State private var full = false
    @State private var textSize: CGFloat = 19
    @State private var savedPage = 0

    var body: some View {
        Group {
            if full, let pdfURL {
                ZStack(alignment: .topLeading) {
                    PDFReader(url: pdfURL, startPage: max(page, 1)) { n, all in pageChanged(n, all) }
                        .ignoresSafeArea()
                    Button { setFull(false) } label: {
                        Image(systemName: "arrow.down.right.and.arrow.up.left")
                            .foregroundColor(.white)
                            .frame(width: 40, height: 40)
                            .background(Circle().fill(Color.black.opacity(0.45)))
                    }
                    .padding(14)
                }
            } else if let pdfURL, item == nil || item?.kind == "pdf" {
                VStack(spacing: 0) {
                    PageHeader(title: item?.title ?? "الكتاب", trailing: item.map { AnyView(tools($0)) })
                        .padding(.horizontal, 14).padding(.vertical, 8)
                        .background(p.bg)
                    PDFReader(url: pdfURL, startPage: max(item?.page ?? 1, 1)) { n, all in pageChanged(n, all) }
                    HStack {
                        Text(pages > 0 ? "صفحة \(page) من \(pages)" : "")
                            .font(.system(size: 12)).foregroundColor(p.b500)
                        Spacer()
                        Button { setFull(true) } label: {
                            Label("ملء الشاشة", systemImage: "arrow.up.left.and.arrow.down.right")
                                .font(.system(size: 12, weight: .semibold))
                        }
                    }
                    .padding(.horizontal, 14).padding(.vertical, 8)
                    .background(p.surface)
                }
                .background(p.bg.ignoresSafeArea())
            } else {
                SubPage(title: item?.title ?? "المكتبة", trailing: item.map { AnyView(tools($0)) }, refresh: { await load() }) {
                    if let item {
                        about(item)
                        content(item)
                    } else {
                        EmptyCard(text: error.isEmpty ? "جارٍ الجلب…" : error)
                    }
                }
            }
        }
        .task(id: itemId) { await load() }
        .onDisappear {
            if page > 0, page != savedPage { let id = itemId, n = page; Task { await ReadProgress.save(id, page: n) } }
            if full { shell.setImmersive(false) }
        }
    }

    // MARK: الأجزاء

    private func tools(_ item: BookItem) -> some View {
        HStack(spacing: 6) {
            Button { Task { await toggleFavorite() } } label: {
                Image(systemName: favorite ? "star.fill" : "star")
                    .foregroundColor(favorite ? p.gold500 : p.b400)
                    .frame(width: 34, height: 34)
            }
            Button { share(Site.origin + "/library/\(item.id)") } label: {
                Image(systemName: "square.and.arrow.up").foregroundColor(p.b500).frame(width: 34, height: 34)
            }
        }
    }

    private func about(_ item: BookItem) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(item.title).font(.system(size: 18, weight: .bold)).foregroundColor(p.b800)
                .fixedSize(horizontal: false, vertical: true)
            let sub = [item.author, item.category].filter { !$0.isEmpty }.joined(separator: " · ")
            if !sub.isEmpty { Text(sub).font(.system(size: 13)).foregroundColor(p.b500) }
            if !item.description.isEmpty {
                Text(item.description).font(.system(size: 13.5)).foregroundColor(p.b700)
                    .fixedSize(horizontal: false, vertical: true)
            }
            if item.canManage {
                PillButton(label: "تعديل المادّة") { shell.goWeb("/library/\(item.id)") }
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .card()
    }

    @ViewBuilder
    private func content(_ item: BookItem) -> some View {
        switch item.kind {
        case "audio":
            player(item)
            if !item.textBody.isEmpty { reader(item.textTitle, item.textBody) }
        case "text":
            reader("", item.body)
            if item.quranSura > 0 { suraNav(item) }
        case "link":
            if let u = URL(string: item.linkUrl), !item.linkUrl.isEmpty {
                WideButton(label: "فتح الرابط") { openURL(u) }
            } else {
                EmptyCard(text: "لا رابطَ لهذه المادّة")
            }
        default:
            pdfGate(item)
        }
    }

    private func pdfGate(_ item: BookItem) -> some View {
        VStack(spacing: 10) {
            if downloading {
                ProgressView()
                Text("جارٍ تنزيل الكتاب…").font(.system(size: 13)).foregroundColor(p.b500)
            } else {
                WideButton(label: "قراءة") { Task { await openPDF(item) } }
                FormNote(text: error)
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity)
        .card()
    }

    private func player(_ item: BookItem) -> some View {
        let mine = audio.itemId == item.id
        return VStack(spacing: 12) {
            if mine {
                Slider(value: Binding(get: { audio.current }, set: { audio.seek($0) }),
                       in: 0...max(audio.duration, 1))
                    .tint(p.primary)
                    .environment(\.layoutDirection, .leftToRight)
                HStack {
                    Text(Audio.clock(audio.current))
                    Spacer()
                    Text(Audio.clock(audio.duration))
                }
                .font(.system(size: 11.5)).foregroundColor(p.b500)
                .environment(\.layoutDirection, .leftToRight)
                HStack(spacing: 22) {
                    Button { audio.skip(-10) } label: { Image(systemName: "gobackward.10").font(.system(size: 24)) }
                    Button { audio.toggle() } label: {
                        Image(systemName: audio.playing ? "pause.circle.fill" : "play.circle.fill")
                            .font(.system(size: 54))
                    }
                    Button { audio.skip(30) } label: { Image(systemName: "goforward.30").font(.system(size: 24)) }
                }
                .foregroundColor(p.primary)
                .environment(\.layoutDirection, .leftToRight)
                Menu {
                    ForEach([0.75, 1.0, 1.25, 1.5, 2.0], id: \.self) { r in
                        Button(String(format: "%g×", r)) { audio.setRate(Float(r)) }
                    }
                } label: {
                    FilterChip(label: "السرعة " + String(format: "%g×", Double(audio.rate)), on: false)
                }
                FormNote(text: audio.failed)
            } else {
                WideButton(label: "استماع") { start(item) }
                if item.seconds > 30 {
                    Text("تتابع من \(Audio.clock(Double(item.seconds)))").font(.system(size: 12)).foregroundColor(p.b500)
                }
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity)
        .card()
    }

    private func reader(_ title: String, _ text: String) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                if !title.isEmpty { Text(title).font(.system(size: 15, weight: .bold)).foregroundColor(p.b700) }
                Spacer()
                Button { textSize = max(14, textSize - 2) } label: { Text("أ−").font(.system(size: 14, weight: .bold)) }
                Button { textSize = min(34, textSize + 2) } label: { Text("أ+").font(.system(size: 16, weight: .bold)) }
            }
            .foregroundColor(p.b600)
            Text(text)
                .font(.system(size: textSize))
                .foregroundColor(p.b800)
                .lineSpacing(textSize * 0.55)
                .multilineTextAlignment(.leading)
                .fixedSize(horizontal: false, vertical: true)
                .textSelection(.enabled)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(18)
        .card()
    }

    private func suraNav(_ item: BookItem) -> some View {
        HStack(spacing: 8) {
            if !item.prevId.isEmpty {
                WideButton(label: "› " + item.prevTitle, secondary: true) { shell.go("/library/\(item.prevId)") }
            }
            if !item.nextId.isEmpty {
                WideButton(label: item.nextTitle + " ‹", secondary: true) { shell.go("/library/\(item.nextId)") }
            }
        }
    }

    // MARK: الأفعال

    private func load() async {
        if Demo.on {
            item = BookItem.parse(Demo.book())
            return
        }
        do {
            let o = try await Net.get("/api/library/\(itemId)")
            guard let it = o.obj("item") else { throw ApiError(code: 404, message: "المادة غير موجودة") }
            let b = BookItem.parse(it)
            item = b
            favorite = b.favorite
            page = b.page
            savedPage = b.page
            error = ""
            if b.kind == "pdf" && LocalFiles.has(b.id, ext: "pdf") { pdfURL = LocalFiles.file(b.id, ext: "pdf") }
            _ = try? await Net.send("POST", "/api/library/\(itemId)")
        } catch {
            if item == nil {
                /* لا شبكة — والكتابُ المحمَّلُ يُقرأ بلا شبكة */
                if LocalFiles.has(itemId, ext: "pdf") {
                    pdfURL = LocalFiles.file(itemId, ext: "pdf")
                } else {
                    self.error = Net.message(error)
                }
            }
        }
    }

    private func openPDF(_ item: BookItem) async {
        if LocalFiles.has(item.id, ext: "pdf") {
            pdfURL = LocalFiles.file(item.id, ext: "pdf")
            return
        }
        downloading = true
        defer { downloading = false }
        do {
            pdfURL = try await LocalFiles.fetch(item.id, from: item.fileUrl, ext: "pdf")
            error = ""
        } catch {
            self.error = Net.message(error)
        }
    }

    private func start(_ item: BookItem) {
        guard let url = absURL(item.fileUrl) else { return }
        Task {
            let cookie = await Api.cookie()
            audio.open(id: item.id, title: item.title, url: url, from: item.seconds, cookie: cookie)
            audio.toggle()
        }
    }

    private func pageChanged(_ n: Int, _ all: Int) {
        page = n
        pages = all
        if abs(n - savedPage) >= 3 {
            savedPage = n
            let id = itemId
            Task { await ReadProgress.save(id, page: n) }
        }
    }

    private func setFull(_ on: Bool) {
        full = on
        shell.setImmersive(on)
    }

    private func toggleFavorite() async {
        let on = !favorite
        favorite = on
        do {
            _ = try await Net.send("POST", "/api/app/v1/library", ["id": itemId, "favorite": on])
        } catch {
            favorite = !on
        }
    }
}
