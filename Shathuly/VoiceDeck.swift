import AVFoundation
import SwiftUI

/// مشغّلُ الرسائل الصوتيّة — واحدٌ للمحادثة كلِّها، فلا يُسمع اثنان معاً. كـ`VoiceDeck` في أندرويد.
@MainActor
final class VoiceDeck: NSObject, ObservableObject, AVAudioPlayerDelegate {
    static let bars = 34
    @Published private(set) var playing = false
    @Published private(set) var src = ""
    @Published private(set) var pos: Double = 0
    @Published private(set) var failed = ""
    @Published private(set) var speed: Float = Float(Keep.get("voice_rate")) ?? 1
    @Published private var peaks: [String: [CGFloat]] = [:]
    private var asked = Set<String>()
    private var player: AVAudioPlayer?
    private var timer: Timer?

    func cycleSpeed() {
        speed = speed == 1 ? 1.5 : speed == 1.5 ? 2 : 1
        Keep.put("voice_rate", String(speed))
        if playing { player?.rate = speed }
    }

    func toggle(_ s: String) {
        if src == s, player != nil {
            if playing { pause() } else { resume() }
            return
        }
        let from = src == s ? pos : 0
        stop()
        src = s
        pos = from
        failed = ""
        playing = true
        Task {
            guard let f = await Self.file(s) else { return fail(s) }
            guard src == s, playing else { return }
            do {
                let p = try AVAudioPlayer(contentsOf: f)
                p.enableRate = true
                p.delegate = self
                p.prepareToPlay()
                p.currentTime = pos
                player = p
                resume()
            } catch { fail(s) }
        }
    }

    private func fail(_ s: String) {
        guard src == s else { return }
        stop()
        failed = s
    }

    private func resume() {
        if Audio.shared.playing { Audio.shared.pause() }
        try? AVAudioSession.sharedInstance().setCategory(.playback)
        try? AVAudioSession.sharedInstance().setActive(true)
        player?.play()
        player?.rate = speed
        playing = true
        timer?.invalidate()
        timer = Timer.scheduledTimer(withTimeInterval: 0.12, repeats: true) { [weak self] _ in
            Task { @MainActor in
                guard let self, let p = self.player, self.playing else { return }
                self.pos = p.currentTime
            }
        }
    }

    func pause() {
        playing = false
        player?.pause()
        timer?.invalidate()
    }

    func seek(_ s: String, _ at: Double) {
        if src != s { stop(); src = s }
        pos = at
        player?.currentTime = at
    }

    func stop() {
        playing = false
        timer?.invalidate()
        timer = nil
        player?.stop()
        player = nil
        src = ""
        pos = 0
    }

    nonisolated func audioPlayerDidFinishPlaying(_ player: AVAudioPlayer, successfully flag: Bool) {
        Task { @MainActor in self.stop() }
    }

    /// التسجيلُ في الجهاز — يُنزَّل مرّةً ويُحفظ في المخبأ.
    static func file(_ s: String) async -> URL? {
        if s.hasPrefix("file://") { return URL(string: s) }
        guard let u = absURL(s) else { return nil }
        let name = u.lastPathComponent
        guard !name.isEmpty, let dir = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first?.appendingPathComponent("voice") else { return nil }
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let f = dir.appendingPathComponent(name)
        if FileManager.default.fileExists(atPath: f.path) { return f }
        var req = URLRequest(url: u)
        if let c = await Api.cookie() { req.setValue(c, forHTTPHeaderField: "Cookie") }
        guard let (d, r) = try? await URLSession.shared.data(for: req), (r as? HTTPURLResponse)?.statusCode == 200 else { return nil }
        try? d.write(to: f)
        return f
    }

    // MARK: موجةُ الصوت

    func wave(_ s: String, seed: String) -> [CGFloat] { peaks[s] ?? Self.seeded(seed) }

    func wantPeaks(_ s: String) {
        guard !s.isEmpty, peaks[s] == nil, asked.insert(s).inserted else { return }
        Task {
            guard let f = await Self.file(s) else { return }
            let got = await Task.detached(priority: .utility) { Self.decode(f) }.value
            if let got { peaks[s] = got }
        }
    }

    /// أطوالٌ ثابتةٌ لكلّ رسالةٍ حتّى تُقرأ موجتُها — كالموقع.
    static func seeded(_ key: String) -> [CGFloat] {
        var h: UInt32 = 2_166_136_261
        for c in key.utf16 { h = (h ^ UInt32(c)) &* 16_777_619 }
        return (0..<bars).map { _ in
            h = (h ^ (h >> 15)) &* 2_246_822_507
            return 0.25 + CGFloat(h % 1000) / 1400
        }
    }

    nonisolated private static func decode(_ f: URL) -> [CGFloat]? {
        guard let a = try? AVAudioFile(forReading: f), a.length > 0,
              let buf = AVAudioPCMBuffer(pcmFormat: a.processingFormat, frameCapacity: AVAudioFrameCount(a.length)),
              (try? a.read(into: buf)) != nil, let ch = buf.floatChannelData?[0] else { return nil }
        let n = Int(buf.frameLength), count = 34
        guard n > count else { return nil }
        let out = (0..<count).map { k -> CGFloat in
            var top: Float = 0
            for i in stride(from: k * n / count, to: (k + 1) * n / count, by: 16) { top = max(top, abs(ch[i])) }
            return CGFloat(top)
        }
        let top = max(out.max() ?? 0, 0.0001)
        return out.map { 0.18 + $0 / top * 0.82 }
    }

    static func clock(_ seconds: Double) -> String {
        let t = Int(max(0, seconds).rounded())
        return "\(t / 60):" + String(format: "%02d", t % 60)
    }
}

/// رسالةٌ صوتيّة — زرٌّ وموجةٌ تُلمس للتقديم، والمدّةُ والسرعة.
struct VoiceNote: View {
    @EnvironmentObject private var deck: VoiceDeck
    @Environment(\.palette) private var p
    let src: String
    let ms: Int
    let mine: Bool
    let seed: String

    var body: some View {
        let me = deck.src == src
        let going = me && deck.playing
        let total = Double(ms) / 1000
        let on = mine && !p.dark ? p.b700 : p.b600
        let off = mine ? on.opacity(0.32) : p.b300.opacity(0.7)
        let done = me && total > 0 ? deck.pos / total : 0
        let speed = (deck.speed == 1.5 ? "1.5" : String(Int(deck.speed))) + "×"
        HStack(spacing: 8) {
            Button { deck.toggle(src) } label: {
                Glyph(going ? Ci.pause : Ci.play, 16, p.onPrimary).frame(width: 40, height: 40).background(Circle().fill(p.primary)).tapArea(2)
            }
            .buttonStyle(Pressable())
            .accessibilityLabel(going ? "إيقاف" : "تشغيل الرسالة الصوتيّة")
            VStack(spacing: 2) {
                GeometryReader { g in
                    HStack(spacing: 2) {
                        /* من اليسار إلى اليمين رسماً، وأوّلُ الصوت في اليمين */
                        ForEach(Array(deck.wave(src, seed: seed).enumerated().reversed()), id: \.offset) { i, v in
                            Capsule().fill(Double(i) / Double(VoiceDeck.bars) < done ? on : off).frame(height: max(3, v * 32))
                        }
                    }
                    .frame(maxHeight: .infinity)
                    .contentShape(Rectangle())
                    .gesture(DragGesture(minimumDistance: 0, coordinateSpace: .local).onChanged { x in
                        guard total > 0 else { return }
                        let k = 1 - min(1, max(0, x.location.x / max(1, g.size.width)))
                        deck.seek(src, Double(k) * total)
                    })
                }
                .environment(\.layoutDirection, .leftToRight)
                .frame(height: 32)
                .accessibilityHidden(true)
                HStack {
                    Text(deck.failed == src ? "تعذّر التشغيل" : VoiceDeck.clock(me && (going || deck.pos > 0) ? deck.pos : total))
                        .font(.app(size: 11)).foregroundColor(p.b600)
                    Spacer()
                    Button { deck.cycleSpeed() } label: {
                        Text(speed).font(.app(size: 10.5, weight: .bold)).foregroundColor(p.b700)
                            .padding(.horizontal, 6).padding(.vertical, 1).background(Capsule().fill(p.b600.opacity(0.1))).tapArea(10)
                    }
                    .buttonStyle(Pressable())
                    .accessibilityLabel("سرعة التشغيل \(speed)")
                }
            }
        }
        .padding(.vertical, 2)
        .onAppear { deck.wantPeaks(src) }
    }
}
