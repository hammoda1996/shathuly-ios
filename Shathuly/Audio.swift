import AVFoundation
import MediaPlayer
import SwiftUI
import UIKit

// MARK: - المشغّل — واحدٌ للتطبيق كلّه، فيبقى الصوتُ إذا خرج من الصفحة (كـ`Player.kt`)

/// موضعُ التشغيل وحدَه: يتغيّر مرّتين في الثانية، فلا تُعاد به إلّا القطعُ التي تعرضه.
final class AudioClock: ObservableObject {
    @Published fileprivate(set) var now: Double = 0
}

/// يُنادى على الخيط الرئيسيّ وحدَه (الواجهةُ ومراقبُ الوقت ومركزُ التحكّم كلُّها عليه).
final class Audio: ObservableObject {
    static let shared = Audio()
    static let speeds: [Float] = [0.75, 1, 1.25, 1.5, 1.75, 2]
    static let sleeps = [5, 10, 15, 30, 45, 60]

    enum Sleep: Equatable { case off, end, at(Date) }

    /// تسجيلُ المكتبة الجاري — ولا يكون مع البثّ المباشر.
    @Published private(set) var track: LibItem?
    @Published private(set) var queue: [LibItem] = []
    @Published private(set) var queueName = ""
    @Published private(set) var itemId = ""
    @Published private(set) var title = ""
    @Published private(set) var playing = false
    @Published private(set) var loading = false
    @Published private(set) var duration: Double = 0
    @Published private(set) var rate: Float = 1
    @Published private(set) var auto = true
    @Published private(set) var repeats = false
    @Published private(set) var sleep: Sleep = .off
    @Published private(set) var failed = ""
    /// الصفحةُ التي يُفتح منها — صفحةُ المادّة أو الدرسُ المباشر.
    @Published private(set) var page = ""
    /// بثٌّ مباشر: لا مدّةَ له ولا يُحفظ موضعُه.
    @Published private(set) var isLive = false

    let clock = AudioClock()
    weak var repo: Repo?

    private var player: AVPlayer?
    private var observer: Any?
    private var ends: [NSObjectProtocol] = []
    private var sleeper: Timer?
    private var sentAt: Double = 0
    private var storedAt: Double = 0
    private var restarted = false
    private var ended = false
    private var held = false
    private var lastBeat = Date.distantPast
    private var opening = 0
    private var cover: MPMediaItemArtwork?

    var active: Bool { player != nil || track != nil }

    init() {
        if let r = Float(Keep.get("player_speed")), Self.speeds.contains(r) { rate = r }
        if Keep.get("player_auto") == "0" { auto = false }
        let c = NotificationCenter.default
        c.addObserver(forName: AVAudioSession.interruptionNotification, object: nil, queue: .main) { [weak self] n in
            self?.interrupted(n)
        }
    }

    func isMine(_ id: String) -> Bool { itemId == id }

    /// الموضعُ بدقّته — لتلوين الكلمة وتحريك النصّ.
    var now: Double {
        guard let p = player, p.currentItem?.status == .readyToPlay else { return clock.now }
        let t = p.currentTime().seconds
        return t.isFinite ? t : clock.now
    }

    // MARK: المكتبة

    /// من أين يُستأنف: أبعدُ ما في الجهاز والخادم — ومن أوّله إن أتمّه.
    func start(of it: LibItem) -> Double {
        let local = Keep.num("lib_sec_" + it.id)
        let at = max(local, Double(it.seconds))
        if Lib.done(it) && local < 5 { return 0 }
        if it.duration > 0 && at > Double(it.duration) * Lib.doneAt { return 0 }
        return at > 5 ? at : 0
    }

    func play(_ it: LibItem, _ list: [LibItem] = [], name: String = "", at: Double? = nil) {
        guard it.kind == "audio", !it.fileUrl.isEmpty else { return }
        var q = list.filter { $0.kind == "audio" && !$0.fileUrl.isEmpty }
        if q.count < 2 { q = [] }
        if track?.id == it.id, player != nil {
            if !q.isEmpty { queue = q; queueName = name }
            failed = ""
            if let at { seek(at) }
            resume()
            return
        }
        save(final: true)
        let from = at ?? start(of: it)
        dropPlayer()
        sentAt = from
        storedAt = from
        restarted = from < 5 && Lib.done(it)
        ended = false
        isLive = false
        track = it
        itemId = it.id
        title = it.title
        page = "/library/" + it.id
        queue = q
        queueName = name
        duration = Double(it.duration)
        clock.now = from
        failed = ""
        playing = true
        loading = true
        repo.map { r in Task { @MainActor in r.opened(it.id) } }
        art(it)
        opening += 1
        let my = opening
        let local = Saved.file(it)
        Task { @MainActor in
            let cookie = await Api.cookie()
            guard my == self.opening, let url = local ?? absURL(it.fileUrl) else { return }
            self.build(url, cookie: cookie, from: from)
        }
    }

    func setQueue(_ list: [LibItem], _ name: String) {
        let q = list.filter { $0.kind == "audio" && !$0.fileUrl.isEmpty }
        guard q.count > 1, q.contains(where: { $0.id == itemId }) else { return }
        queue = q
        queueName = name
    }

    func neighbour(_ step: Int) -> LibItem? {
        guard let i = queue.firstIndex(where: { $0.id == itemId }), queue.indices.contains(i + step) else { return nil }
        return queue[i + step]
    }

    func skipTrack(_ step: Int) { if let n = neighbour(step) { play(n, queue, name: queueName) } }

    // MARK: البثّ المباشر

    /// يفتح بثّاً (أو يُبقي الجاريَ إن كان هو نفسَه).
    func open(id: String, title: String, url: URL, from seconds: Int, cookie: String?,
              page: String = "", live: Bool = false) {
        if itemId == id, player != nil { return }
        stop()
        itemId = id
        self.title = title
        self.page = page.isEmpty ? "/library/\(id)" : page
        isLive = live
        failed = ""
        build(url, cookie: cookie, from: Double(seconds), go: false)
    }

    // MARK: التحكّم

    func toggle() {
        guard active else { return }
        if playing { pause() } else { resume() }
    }

    func pause(byCall: Bool = false) {
        player?.pause()
        playing = false
        loading = false
        held = byCall
        save(final: true)
        info()
    }

    func resume() {
        guard let p = player else {
            if let t = track { let q = queue, n = queueName, at = clock.now; track = nil; play(t, q, name: n, at: at) }
            return
        }
        if ended {
            ended = false
            restarted = true
            sentAt = 0
            storedAt = 0
        }
        if p.currentItem?.status == .failed, let t = track {
            let q = queue, n = queueName, at = clock.now
            dropPlayer()
            track = nil
            play(t, q, name: n, at: at)
            return
        }
        try? AVAudioSession.sharedInstance().setActive(true)
        p.defaultRate = 1
        p.playImmediately(atRate: isLive ? 1 : rate)
        playing = true
        held = false
        failed = ""
        info()
    }

    func skip(_ by: Double) { seek(now + by) }

    func seek(_ to: Double) {
        guard active, !isLive else { return }
        let t = max(0, min(duration > 0 ? duration : .greatestFiniteMagnitude, to))
        clock.now = t
        ended = false
        player?.seek(to: CMTime(seconds: t, preferredTimescale: 1000), toleranceBefore: .zero, toleranceAfter: .zero)
        info(at: t)
    }

    func setRate(_ r: Float) {
        rate = r
        Keep.put("player_speed", "\(r)")
        if playing && !isLive { player?.rate = r }
        info()
    }

    func setAuto(_ on: Bool) {
        auto = on
        Keep.put("player_auto", on ? "1" : "0")
    }

    func setRepeats(_ on: Bool) { repeats = on }

    /// دقائقُ حتّى يسكت، و٠ بلا مؤقّت، و−١ بآخر التسجيل.
    func setSleep(_ minutes: Int) {
        sleeper?.invalidate()
        sleeper = nil
        if minutes == 0 { sleep = .off } else if minutes < 0 { sleep = .end } else {
            sleep = .at(Date().addingTimeInterval(Double(minutes) * 60))
            let t = Timer(timeInterval: Double(minutes) * 60, repeats: false) { [weak self] _ in self?.sleepNow() }
            RunLoop.main.add(t, forMode: .common)
            sleeper = t
        }
    }

    var sleepLeft: Int {
        if case .at(let d) = sleep { return max(1, Int((d.timeIntervalSinceNow / 60).rounded(.up))) }
        return 0
    }

    private func sleepNow() {
        guard case .at(let d) = sleep, Date() >= d.addingTimeInterval(-1) else { return }
        sleeper?.invalidate()
        sleeper = nil
        sleep = .off
        if playing { pause() }
    }

    func stop() {
        save(final: true)
        opening += 1
        dropPlayer()
        sleeper?.invalidate()
        sleeper = nil
        sleep = .off
        repeats = false
        held = false
        ended = false
        track = nil
        queue = []
        queueName = ""
        playing = false
        loading = false
        duration = 0
        itemId = ""
        title = ""
        page = ""
        failed = ""
        isLive = false
        cover = nil
        clock.now = 0
        MPNowPlayingInfoCenter.default().nowPlayingInfo = nil
    }

    // MARK: داخليّ

    private func build(_ url: URL, cookie: String?, from: Double, go: Bool = true) {
        try? AVAudioSession.sharedInstance().setCategory(.playback, mode: isLive ? .spokenAudio : .default)
        try? AVAudioSession.sharedInstance().setActive(true)
        var options: [String: Any] = [:]
        if let cookie, !url.isFileURL { options["AVURLAssetHTTPHeaderFieldsKey"] = ["Cookie": cookie] }
        let item = AVPlayerItem(asset: AVURLAsset(url: url, options: options))
        /* تلاوةٌ وكلام: لا يتغيّر علوُّ الصوت مع السرعة */
        item.audioTimePitchAlgorithm = .timeDomain
        let p = AVPlayer(playerItem: item)
        player = p
        if from > 0 { p.seek(to: CMTime(seconds: from, preferredTimescale: 1000), toleranceBefore: .zero, toleranceAfter: .zero) }
        observer = p.addPeriodicTimeObserver(forInterval: CMTime(seconds: 0.5, preferredTimescale: 10), queue: .main) { [weak self] t in
            self?.tick(t)
        }
        let c = NotificationCenter.default
        ends = [
            c.addObserver(forName: .AVPlayerItemDidPlayToEndTime, object: item, queue: .main) { [weak self] _ in self?.finished() },
            c.addObserver(forName: .AVPlayerItemFailedToPlayToEndTime, object: item, queue: .main) { [weak self] _ in self?.broke() },
        ]
        remote()
        if go && playing { resume() } else { info() }
        watchStart()
    }

    private func dropPlayer() {
        if let observer { player?.removeTimeObserver(observer) }
        observer = nil
        ends.forEach { NotificationCenter.default.removeObserver($0) }
        ends = []
        player?.pause()
        player = nil
    }

    /// قبل أن يبدأ لا تأتي نبضاتُ الوقت — فيُسأل عن حاله حتّى يبدأ أو يتعذّر.
    private func watchStart() {
        let my = opening
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) { [weak self] in
            guard let self, my == self.opening, let p = self.player else { return }
            if p.currentItem?.status == .failed { self.broke(); return }
            self.state()
            if self.loading || p.currentItem?.status == .unknown { self.watchStart() }
        }
    }

    private func broke() {
        failed = isLive ? "تعذّر تشغيل البثّ" : "تعذّر تحميل التسجيل — تحقّق من الشبكة"
        playing = false
        loading = false
        info()
    }

    private func state() {
        guard let p = player else { return }
        let wait = playing && p.timeControlStatus == .waitingToPlayAtSpecifiedRate
        if wait != loading { loading = wait }
        if let d = p.currentItem?.duration.seconds, d.isFinite, d > 0, abs(d - duration) > 0.05 {
            duration = d
            info()
        }
    }

    private func tick(_ t: CMTime) {
        guard let p = player else { return }
        if p.currentItem?.status == .failed { if failed.isEmpty { broke() }; return }
        if p.currentItem?.status == .readyToPlay, t.seconds.isFinite { clock.now = t.seconds }
        /* أوقفه النظامُ (نزعُ السمّاعة أو مركزُ التحكّم) — فيوافقه الزرّ */
        if playing && p.timeControlStatus == .paused && !ended && p.currentItem?.status == .readyToPlay {
            playing = false
            save(final: true)
            info()
        }
        state()
        if playing { save(final: false) }
        /* حضورُ الدرس المباشر — نبضةٌ كلَّ دقيقةٍ ما دام يُسمع */
        if isLive && playing && Date().timeIntervalSince(lastBeat) > 60 {
            lastBeat = Date()
            Task { _ = try? await Net.send("POST", "/api/live/attend") }
        }
    }

    private func finished() {
        if isLive { return }
        done()
        ended = true
        playing = false
        if sleep == .end { sleep = .off; rest(); return }
        if repeats {
            clock.now = 0
            player?.seek(to: .zero)
            resume()
            return
        }
        if auto, neighbour(1) != nil { skipTrack(1); return }
        rest()
    }

    private func rest() {
        clock.now = 0
        player?.seek(to: .zero)
        info(at: 0)
    }

    private func interrupted(_ n: Notification) {
        guard let raw = n.userInfo?[AVAudioSessionInterruptionTypeKey] as? UInt,
              let type = AVAudioSession.InterruptionType(rawValue: raw) else { return }
        switch type {
        case .began:
            if playing { pause(byCall: true) }
        case .ended:
            let opt = AVAudioSession.InterruptionOptions(rawValue: n.userInfo?[AVAudioSessionInterruptionOptionKey] as? UInt ?? 0)
            if held && !playing && opt.contains(.shouldResume) { resume() }
            held = false
        @unknown default: break
        }
    }

    private func save(final: Bool) {
        guard let t = track, !isLive, !ended, player != nil else { return }
        let s = now
        if s <= 0 { return }
        if final || abs(s - storedAt) >= 5 {
            storedAt = s
            Keep.put("lib_sec_" + t.id, "\(Int(s))")
        }
        if s <= 30 || (!final && abs(s - sentAt) < 30) || Int(s) == Int(sentAt) { return }
        sentAt = s
        let rewind = restarted
        restarted = false
        put(t.id, Int(s), duration > 0 ? min(1, s / duration) : 0, rewind)
    }

    private func done() {
        guard let t = track else { return }
        sentAt = 0
        storedAt = 0
        Keep.put("lib_sec_" + t.id, "0")
        put(t.id, 0, 1, true)
    }

    private func put(_ id: String, _ s: Int, _ pct: Double, _ rewind: Bool) {
        let r = repo
        Task { @MainActor in
            r?.patchItem(id) { $0.seconds = s; $0.pct = pct; $0.progressAt = Date() }
            if Demo.on { return }
            _ = try? await Net.send("PUT", "/api/library/\(id)/progress", ["seconds": s, "pct": pct, "rewind": rewind])
        }
    }

    /// شاشةُ القفل ومركزُ التحكّم.
    private func info(at: Double? = nil) {
        guard active else { return }
        var i: [String: Any] = [
            MPMediaItemPropertyTitle: title,
            MPMediaItemPropertyArtist: track?.author.isEmpty == false ? track!.author : Site.name,
            MPNowPlayingInfoPropertyElapsedPlaybackTime: at ?? now,
            MPNowPlayingInfoPropertyPlaybackRate: playing ? Double(isLive ? 1 : rate) : 0,
            MPNowPlayingInfoPropertyIsLiveStream: isLive,
        ]
        if !isLive { i[MPMediaItemPropertyPlaybackDuration] = duration }
        if let cover { i[MPMediaItemPropertyArtwork] = cover }
        MPNowPlayingInfoCenter.default().nowPlayingInfo = i
    }

    private func art(_ it: LibItem) {
        cover = nil
        guard let u = absURL(it.cover) else { return }
        Task { @MainActor in
            guard let (d, _) = try? await URLSession.shared.data(from: u), let img = UIImage(data: d), self.itemId == it.id else { return }
            self.cover = MPMediaItemArtwork(boundsSize: img.size) { _ in img }
            self.info()
        }
    }

    private var remoteSet = false
    private func remote() {
        if remoteSet { return }
        remoteSet = true
        let c = MPRemoteCommandCenter.shared()
        func on(_ cmd: MPRemoteCommand, _ run: @escaping (Audio) -> Void) {
            cmd.addTarget { [weak self] _ in
                DispatchQueue.main.async { if let self { run(self) } }
                return .success
            }
        }
        on(c.playCommand) { if !$0.playing { $0.resume() } }
        on(c.pauseCommand) { if $0.playing { $0.pause() } }
        on(c.togglePlayPauseCommand) { $0.toggle() }
        c.skipForwardCommand.preferredIntervals = [30]
        on(c.skipForwardCommand) { $0.skip(30) }
        c.skipBackwardCommand.preferredIntervals = [10]
        on(c.skipBackwardCommand) { $0.skip(-10) }
        c.changePlaybackPositionCommand.addTarget { [weak self] e in
            guard let e = e as? MPChangePlaybackPositionCommandEvent else { return .commandFailed }
            DispatchQueue.main.async { self?.seek(e.positionTime) }
            return .success
        }
    }

    static func clock(_ s: Double) -> String {
        guard s.isFinite, s >= 0 else { return "0:00" }
        let t = Int(s), h = t / 3600, m = (t % 3600) / 60, sec = t % 60
        return h > 0 ? String(format: "%d:%02d:%02d", h, m, sec) : String(format: "%d:%02d", m, sec)
    }
}

// MARK: - ما حُمّل في الجهاز

/// موادُّ المكتبة المحمّلة لتُفتح بلا شبكة — كـ`Downloads.kt`.
@MainActor
final class Saved: ObservableObject {
    static let shared = Saved()
    /// ما يُحمَّل الآن وكم بلغ (٪).
    @Published private(set) var running: [String: Int] = [:]
    private var watch: [String: NSKeyValueObservation] = [:]

    nonisolated static func ext(_ url: String) -> String {
        let file = url.components(separatedBy: "?")[0]
        let e = (file as NSString).pathExtension.lowercased()
        return e.isEmpty || e.count > 5 ? "pdf" : e
    }

    nonisolated static func file(_ it: LibItem) -> URL? {
        guard it.kind != "link", !it.fileUrl.isEmpty else { return nil }
        let e = ext(it.fileUrl)
        return LocalFiles.has(it.id, ext: e) ? LocalFiles.file(it.id, ext: e) : nil
    }

    func remove(_ it: LibItem) {
        LocalFiles.remove(it.id, ext: Self.ext(it.fileUrl))
        objectWillChange.send()
    }

    func fetch(_ it: LibItem) async -> String {
        guard running[it.id] == nil, let url = absURL(it.fileUrl) else { return "" }
        running[it.id] = 0
        defer { running[it.id] = nil; watch[it.id] = nil }
        var req = URLRequest(url: url)
        req.timeoutInterval = 120
        if let c = await Api.cookie() { req.setValue(c, forHTTPHeaderField: "Cookie") }
        let dest = LocalFiles.file(it.id, ext: Self.ext(it.fileUrl))
        let id = it.id
        return await withCheckedContinuation { done in
            let task = URLSession.shared.downloadTask(with: req) { tmp, resp, _ in
                let code = (resp as? HTTPURLResponse)?.statusCode ?? 0
                guard let tmp, (200..<300).contains(code) else {
                    done.resume(returning: "تعذّر التحميل — تحقّق من الشبكة")
                    return
                }
                try? FileManager.default.removeItem(at: dest)
                do {
                    try FileManager.default.moveItem(at: tmp, to: dest)
                    done.resume(returning: "")
                } catch {
                    done.resume(returning: "تعذّر الحفظ في الجهاز")
                }
            }
            watch[id] = task.progress.observe(\.fractionCompleted) { pr, _ in
                let n = Int(pr.fractionCompleted * 100)
                Task { @MainActor in if Saved.shared.running[id] != nil, Saved.shared.running[id] != n { Saved.shared.running[id] = n } }
            }
            task.resume()
        }
    }

    /// تنزيلُ ملفّ الصوت ليُحفظ في «الملفّات» أو يُرسل — للمشرفين.
    func export(_ it: LibItem) async {
        Toast.show("جارٍ تنزيل الصوت…")
        let had = Self.file(it) != nil
        if !had {
            let why = await fetch(it)
            if !why.isEmpty { Toast.show(why); return }
        }
        guard let src = Self.file(it) else { return }
        let name = (it.broadcast ? "\(it.title.prefix(50)) - \(it.createdAt.map(LibGroup.weekdayDate) ?? "")" : it.title)
            .components(separatedBy: CharacterSet(charactersIn: "\\/:*?\"<>|\n")).joined(separator: " ")
            .trimmingCharacters(in: .whitespaces)
        let out = FileManager.default.temporaryDirectory.appendingPathComponent(name + "." + src.pathExtension)
        try? FileManager.default.removeItem(at: out)
        guard (try? FileManager.default.copyItem(at: src, to: out)) != nil, let top = Shell.topController() else { return }
        /* حُمّل لأجل التصدير وحدَه — فلا يبقى في التطبيق */
        if !had { remove(it) }
        let vc = UIActivityViewController(activityItems: [out], applicationActivities: nil)
        vc.popoverPresentationController?.sourceView = top.view
        vc.popoverPresentationController?.sourceRect = CGRect(x: top.view.bounds.midX, y: top.view.bounds.midY, width: 0, height: 0)
        top.present(vc, animated: true)
    }
}

// MARK: - المشغّل المصغّر

/// شريطٌ صغيرٌ فوق الشريط السفليّ ما دام تسجيلٌ يُسمع وصفحتُه غيرُ ظاهرة.
struct NowPlayingBar: View {
    @EnvironmentObject private var shell: Shell
    @ObservedObject private var audio = Audio.shared
    @Environment(\.palette) private var p

    var body: some View {
        VStack(spacing: 0) {
            Rectangle().fill(p.sand200).frame(height: 1)
            if !audio.isLive { MiniLine() }
            HStack(spacing: 0) {
                Button { audio.toggle() } label: {
                    Group {
                        if audio.loading { Spinner(size: 20, color: p.onPrimary) } else {
                            Glyph(audio.playing ? Li.pause : Li.play, 20, p.onPrimary)
                        }
                    }
                    .frame(width: 44, height: 44)
                    .background(Circle().fill(p.primary))
                }
                .buttonStyle(Pressable())
                .accessibilityLabel(audio.playing ? "إيقافٌ مؤقّت" : "تشغيل")
                Button { shell.go(audio.page) } label: {
                    VStack(alignment: .leading, spacing: 1) {
                        Text(audio.title).font(.app(size: 14, weight: .bold)).foregroundColor(p.b800).lineLimit(1)
                        MiniTime()
                    }
                    .padding(.horizontal, 8).padding(.vertical, 4)
                    .lead()
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                if !audio.isLive {
                    Button { audio.skip(30) } label: {
                        Text(verbatim: "+30").font(.app(size: 13, weight: .bold)).foregroundColor(p.b700)
                            .frame(width: 44, height: 44).contentShape(Rectangle())
                    }
                    .buttonStyle(Pressable())
                    .accessibilityLabel("تقديم ٣٠ ثانية")
                    if audio.neighbour(1) != nil {
                        GlyphButton(Li.next, "التالية في القائمة") { audio.skipTrack(1) }
                    }
                }
                GlyphButton(Ic.close, "إغلاق المشغّل", color: p.b600) { audio.stop() }
            }
            .padding(.leading, 12).padding(.trailing, 6).padding(.vertical, 6)
        }
        .background(p.surface)
    }
}

private struct MiniLine: View {
    @ObservedObject private var clock = Audio.shared.clock
    @Environment(\.palette) private var p

    var body: some View {
        GeometryReader { g in
            let total = Audio.shared.duration
            ZStack(alignment: .leading) {
                p.b100
                p.gold500.frame(width: total > 0 ? g.size.width * min(1, clock.now / total) : 0)
            }
        }
        .frame(height: 3)
        .environment(\.layoutDirection, .leftToRight)
        .accessibilityHidden(true)
    }
}

private struct MiniTime: View {
    @ObservedObject private var clock = Audio.shared.clock
    @Environment(\.palette) private var p

    var body: some View {
        let a = Audio.shared
        Text(line(a)).font(.app(size: 12)).foregroundColor(a.failed.isEmpty ? p.b600 : p.errFg).lineLimit(1)
    }

    private func line(_ a: Audio) -> String {
        if !a.failed.isEmpty { return a.failed }
        guard let t = a.track else { return "الدرس المباشر" }
        var by = t.author.isEmpty ? (t.category.isEmpty ? "مكتبة الملتقى" : t.category) : t.author
        if !a.queue.isEmpty, t.broadcast, let d = t.createdAt { by = LibGroup.weekdayDate(d) }
        let time = Audio.clock(clock.now) + (a.duration > 0 ? " / " + Audio.clock(a.duration) : "")
        return "\(by) · \u{2066}\(time)\u{2069}"
    }
}
