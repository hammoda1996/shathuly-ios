import AVFoundation
import SwiftUI
import UIKit

/// مسجّلُ الرسائل الصوتيّة — ضغطٌ مطوّلٌ يُرسل عند الإفلات، ولمسةٌ أو سحبٌ إلى أعلى تُقفله بلا يد.
@MainActor
final class VoiceRecorder: ObservableObject {
    enum State { case none, hold, locked, preview }
    @Published var state = State.none
    @Published private(set) var seconds: Double = 0
    @Published private(set) var levels: [CGFloat] = []
    private(set) var file: URL?
    private var rec: AVAudioRecorder?
    private var timer: Timer?
    private var startedAt = Date()
    var onLimit: (() -> Void)?
    var onTick: (() -> Void)?

    var going: Bool { state == .hold || state == .locked }

    /// يُرجع رسالةَ الخطأ أو لا شيء.
    func start(_ mode: State) async -> String? {
        guard state == .none else { return nil }
        let ok = await withCheckedContinuation { go in AVAudioSession.sharedInstance().requestRecordPermission { go.resume(returning: $0) } }
        guard ok else { return "لم يُسمح بالمايكروفون — فعّله من إعدادات التطبيق" }
        guard state == .none else { return nil }
        if Audio.shared.playing { Audio.shared.pause() }
        let f = FileManager.default.temporaryDirectory.appendingPathComponent("rec-\(Int(Date().timeIntervalSince1970 * 1000)).m4a")
        do {
            let s = AVAudioSession.sharedInstance()
            try s.setCategory(.playAndRecord, mode: .default, options: [.defaultToSpeaker, .allowBluetooth])
            try s.setActive(true)
            let r = try AVAudioRecorder(url: f, settings: [AVFormatIDKey: Int(kAudioFormatMPEG4AAC), AVSampleRateKey: 44100,
                                                          AVNumberOfChannelsKey: 1, AVEncoderBitRateKey: 64000])
            r.isMeteringEnabled = true
            guard r.record() else { return "تعذّر بدء التسجيل" }
            rec = r
        } catch { return "تعذّر بدء التسجيل" }
        file = f
        startedAt = Date()
        seconds = 0
        levels = []
        state = mode
        UIImpactFeedbackGenerator(style: .medium).impactOccurred()
        timer = Timer.scheduledTimer(withTimeInterval: 0.15, repeats: true) { [weak self] _ in Task { @MainActor in self?.tick() } }
        return nil
    }

    private func tick() {
        guard let r = rec, going else { return }
        seconds = Date().timeIntervalSince(startedAt)
        r.updateMeters()
        levels.append(CGFloat(min(1, pow(10, Double(r.peakPower(forChannel: 0)) / 20) * 2)))
        if levels.count > 28 { levels.removeFirst() }
        onTick?()
        if seconds >= 300 { onLimit?() }
    }

    /// يوقف التسجيل — ويُرجع الملفَّ إن كان أطولَ من ثمانية أعشار الثانية.
    func finish() -> (URL, Int)? {
        guard let r = rec else { return nil }
        let ms = Int(Date().timeIntervalSince(startedAt) * 1000)
        r.stop()
        rec = nil
        timer?.invalidate()
        try? AVAudioSession.sharedInstance().setCategory(.playback)
        seconds = Double(ms) / 1000
        guard ms >= 800, let f = file else { return nil }
        return (f, ms)
    }

    func drop() {
        rec?.stop()
        rec = nil
        timer?.invalidate()
        if let f = file { try? FileManager.default.removeItem(at: f) }
        file = nil
        state = .none
    }

    /// أُرسل — فلا يُحذف ملفُّه حتّى يُرفع.
    func release() {
        file = nil
        state = .none
    }
}

/// صندوقُ الكتابة — كـ`ChatComposer.kt`: الوجوهُ والمرفقاتُ والردُّ والتعديلُ والتسجيل.
struct ChatComposer: View {
    @EnvironmentObject private var deck: VoiceDeck
    @Environment(\.palette) private var p
    @Environment(\.scenePhase) private var phase
    @StateObject private var rec = VoiceRecorder()
    @Binding var text: String
    @Binding var reply: ChatMsg?
    @Binding var editing: ChatMsg?
    var typing: FocusState<Bool>.Binding
    let replyName: String
    let people: [ChatPerson]
    let canVoice: Bool
    let canAttach: Bool
    let submit: () -> Void
    let voice: (URL, Int) -> Void
    let image: () -> Void
    let file: () -> Void
    let ping: (String) -> Void
    let failed: (String) -> Void
    @State private var emoji = false
    @State private var attach = false
    @State private var pressed = false
    @State private var pressAt = Date()
    @State private var shift = CGSize.zero

    private static let emojis = [
        "😊", "🙂", "😁", "😂", "🥰", "😍", "😇", "😉", "🤔", "😢", "😔", "🤲", "🙏", "👍", "👌", "👏",
        "🤝", "❤️", "💚", "🤍", "🌹", "🌸", "💐", "🌿", "🍃", "✨", "💫", "⭐", "🌙", "☀️", "📿", "📖",
        "🕌", "🕋", "☕", "🎁", "🎉", "✅", "💯", "🔥",
    ]

    private var blank: Bool { text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
    private var micOn: Bool { canVoice && editing == nil && blank && (rec.state == .none || rec.state == .hold) }

    var body: some View {
        VStack(spacing: 0) {
            Hr(color: p.sand200.opacity(0.7))
            VStack(spacing: 6) {
                if rec.state == .none {
                    if let about = editing ?? reply { aboutBar(about) }
                    if emoji { faces }
                    if attach { attachBar }
                    if !matches.isEmpty { mentions }
                }
                HStack(alignment: .bottom, spacing: 6) {
                    middle
                    side.frame(width: 46, height: 46)
                }
            }
            .padding(.horizontal, 8).padding(.top, 6).padding(.bottom, 8)
            .frame(maxWidth: 760)
        }
        .frame(maxWidth: .infinity)
        .background(p.sand50.ignoresSafeArea(edges: .bottom))
        .onAppear {
            rec.onTick = { ping("recording") }
            rec.onLimit = { send() }
        }
        .onDisappear { rec.drop() }
        .onChange(of: text) { t in if typing.wrappedValue && !t.isEmpty { ping("typing") } }
        .onChange(of: typing.wrappedValue) { on in if on { emoji = false } }
        .onChange(of: phase) { now in if now != .active && rec.going { preview() } }
    }

    private func aboutBar(_ m: ChatMsg) -> some View {
        HStack(spacing: 0) {
            Rectangle().fill(p.primary).frame(width: 3, height: 46)
            Glyph(editing != nil ? Ic.pencil : Ci.reply, 16, p.dark ? p.b600 : p.primary).padding(.leading, 10)
            VStack(alignment: .leading, spacing: 0) {
                Text(editing != nil ? "تعديل الرسالة" : "الردّ على \(replyName)").font(.app(size: 12, weight: .bold)).foregroundColor(p.dark ? p.b600 : p.primary).lineLimit(1)
                Text(m.content.replacingOccurrences(of: "\n", with: " ")).font(.app(size: 12.5)).foregroundColor(p.b600).lineLimit(1)
            }
            .padding(.leading, 8).lead()
            GlyphButton(Ic.close, editing != nil ? "إلغاء التعديل" : "إلغاء الردّ", size: 16, box: 36, color: p.b600) {
                if editing != nil { text = "" }
                editing = nil
                reply = nil
            }
            .padding(.trailing, 4)
        }
        .background(p.surface)
        .clipShape(RoundedRectangle(cornerRadius: 12))
    }

    private var faces: some View {
        ScrollView {
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 0), count: 8), spacing: 0) {
                ForEach(Self.emojis, id: \.self) { e in
                    Button { text += e } label: { Text(e).font(.system(size: 22)).frame(maxWidth: .infinity, minHeight: 40).contentShape(Rectangle()) }
                        .buttonStyle(Pressable())
                }
            }
            .padding(6)
        }
        .frame(height: 176)
        .flat()
    }

    private var attachBar: some View {
        HStack(spacing: 8) {
            attachItem(Ci.image, "صورة", image)
            attachItem(Ci.file, "ملف PDF", file)
        }
    }

    private func attachItem(_ mark: Mark, _ label: String, _ go: @escaping () -> Void) -> some View {
        Button {
            attach = false
            go()
        } label: {
            HStack(spacing: 8) {
                Glyph(mark, 20, p.b700)
                Text(label).font(.app(size: 14, weight: .bold)).foregroundColor(p.b700)
            }
            .frame(maxWidth: .infinity, minHeight: 44).flat(radius: 12)
        }
        .buttonStyle(Pressable())
    }

    // MARK: ذكرُ الأسماء

    private var query: String? {
        guard let at = text.lastIndex(of: "@"), at == text.startIndex || text[text.index(before: at)].isWhitespace else { return nil }
        let q = String(text[text.index(after: at)...])
        return q.count > 24 || q.contains(where: \.isWhitespace) ? nil : q
    }

    private var matches: [ChatPerson] {
        guard !people.isEmpty, let q = query else { return [] }
        return Array(people.filter { q.isEmpty || $0.name.contains(q) }.prefix(6))
    }

    private var mentions: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 6) {
                ForEach(matches, id: \.id) { m in
                    Button {
                        guard let at = text.lastIndex(of: "@") else { return }
                        text = String(text[..<at]) + "@" + m.name.split(whereSeparator: \.isWhitespace).joined(separator: " ") + " "
                    } label: {
                        HStack(spacing: 6) {
                            Face(name: m.name, url: m.avatar, size: 26)
                            Text(m.name).font(.app(size: 13, weight: .bold)).foregroundColor(p.b700).lineLimit(1)
                        }
                        .padding(.leading, 4).padding(.trailing, 12).frame(height: 36).flat(radius: 18)
                    }
                    .buttonStyle(Pressable())
                }
            }
        }
    }

    // MARK: الوسط

    @ViewBuilder
    private var middle: some View {
        switch rec.state {
        case .none:
            HStack(alignment: .bottom, spacing: 0) {
                GlyphButton(Ci.smile, "الوجوه التعبيريّة", size: 22, color: emoji ? p.b700 : p.b500) {
                    emoji.toggle()
                    attach = false
                    if emoji { typing.wrappedValue = false }
                }
                TextField("اكتب رسالتك...", text: $text, axis: .vertical)
                    .lineLimit(1...5)
                    .focused(typing)
                    .font(.app(size: 16)).foregroundColor(p.b800)
                    .padding(.vertical, 11)
                if canAttach && editing == nil {
                    GlyphButton(Ci.clip, "إرفاق صورة أو ملف", size: 20, color: attach ? p.b700 : p.b500) {
                        attach.toggle()
                        emoji = false
                    }
                } else { Color.clear.frame(width: 14, height: 1) }
            }
            .frame(minHeight: 46)
            .flat(radius: 23)
        case .preview:
            HStack(spacing: 4) {
                GlyphButton(Ci.trash, "حذف التسجيل", size: 20, box: 40, color: p.red) {
                    deck.stop()
                    rec.drop()
                }
                VoiceNote(src: rec.file?.absoluteString ?? "", ms: Int(rec.seconds * 1000), mine: false, seed: rec.file?.lastPathComponent ?? "")
            }
            .padding(.leading, 6).padding(.trailing, 12)
            .flat(radius: 23)
        case .hold, .locked:
            HStack(spacing: 8) {
                GlyphButton(Ci.trash, "إلغاء التسجيل", size: 20, box: 40, color: p.red) { rec.drop() }
                Circle().fill(Color(hex: 0xDC2626)).frame(width: 10, height: 10)
                Text(VoiceDeck.clock(rec.seconds)).font(.app(size: 14, weight: .bold)).foregroundColor(p.red).monospacedDigit()
                HStack(spacing: 2) {
                    ForEach(Array(rec.levels.reversed().enumerated()), id: \.offset) { _, v in
                        Capsule().fill(Color(hex: 0xF87171)).frame(width: 3, height: max(3, v * 24))
                    }
                }
                .frame(maxWidth: .infinity, minHeight: 24, maxHeight: 24, alignment: .leading).clipped()
                if rec.state == .hold {
                    Text(shift.width > 40 ? "أفلِت للإلغاء" : "اسحب للأعلى للقفل").font(.app(size: 11.5)).foregroundColor(p.b600).padding(.trailing, 8)
                } else {
                    GlyphButton(Ci.stop, "إيقاف وسماع التسجيل", size: 16, box: 40) { preview() }
                }
            }
            .padding(.horizontal, 6).frame(minHeight: 46)
            .flat(radius: 23, line: p.red.opacity(0.3))
        }
    }

    // MARK: زرُّ الإرسال والتسجيل

    @ViewBuilder
    private var side: some View {
        if micOn {
            Glyph(Ci.mic, 20, p.onPrimary).frame(width: 46, height: 46)
                .background(Circle().fill(rec.state == .hold ? Color(hex: 0xDC2626) : p.primary))
                .scaleEffect(rec.state == .hold ? 1.25 : 1)
                .offset(shift)
                .overlay(alignment: .top) {
                    if rec.state == .hold {
                        Glyph(Ci.lock, 16, p.b700).padding(.horizontal, 10).padding(.vertical, 16).flat(radius: 18)
                            .opacity(min(1, max(0.4, 0.4 - shift.height / 70))).offset(y: -64).allowsHitTesting(false)
                    }
                }
                /* الإزاحةُ بالاتّجاه الحقيقيّ لا المقلوب في العربيّة */
                .environment(\.layoutDirection, .leftToRight)
                .gesture(hold)
                .accessibilityLabel("تسجيل رسالة صوتيّة")
                .accessibilityAddTraits(.isButton)
                .accessibilityAction { start(.locked) }
        } else {
            Button(action: send) {
                Glyph(Ci.send, 20, p.onPrimary).frame(width: 46, height: 46).background(Circle().fill(p.primary))
            }
            .buttonStyle(Pressable())
            .opacity(rec.state == .none && blank ? 0.4 : 1)
            .disabled(rec.state == .none && blank)
            .accessibilityLabel(editing != nil ? "حفظ التعديل" : rec.state != .none ? "إرسال التسجيل" : "إرسال")
        }
    }

    private var hold: some Gesture {
        DragGesture(minimumDistance: 0, coordinateSpace: .global)
            .onChanged { x in
                if !pressed {
                    guard rec.state == .none else { return }
                    pressed = true
                    pressAt = Date()
                    start(.hold)
                    return
                }
                guard rec.state == .hold else { return }
                shift = CGSize(width: max(0, x.translation.width), height: min(0, x.translation.height))
                if x.translation.height < -60 {
                    rec.state = .locked
                    shift = .zero
                }
            }
            .onEnded { _ in
                let away = shift.width > 80
                pressed = false
                shift = .zero
                guard rec.state == .hold else { return }
                if Date().timeIntervalSince(pressAt) < 0.4 { rec.state = .locked } else if away { rec.drop() } else { send() }
            }
    }

    private func start(_ mode: VoiceRecorder.State) {
        deck.stop()
        emoji = false
        attach = false
        Task {
            if let e = await rec.start(mode) { return failed(e) }
            /* أفلت قبل أن يبدأ (كسؤال الإذن أوّلَ مرّة) — فيُقفل ولا يضيع */
            if rec.state == .hold && !pressed { rec.state = .locked }
        }
    }

    private func preview() {
        ping("idle")
        if rec.finish() != nil { rec.state = .preview } else {
            rec.drop()
            failed("التسجيل قصير جداً")
        }
    }

    private func send() {
        switch rec.state {
        case .none:
            emoji = false
            submit()
        case .preview:
            deck.stop()
            if let f = rec.file { voice(f, Int(rec.seconds * 1000)) }
            rec.release()
        case .hold, .locked:
            ping("idle")
            if let (f, ms) = rec.finish() {
                voice(f, ms)
                rec.release()
            } else {
                rec.drop()
                failed("التسجيل قصير جداً")
            }
        }
    }
}
