import SwiftUI
import UIKit

// MARK: - صفحةُ الاستماع — كـ`AudioPage.kt` في أندرويد

/// مشغّلُ هذه المادّة: يحفظ الموضعَ الذي تريده قبل أن تُشغَّل، ثمّ يأخذه من المشغّل العامّ.
final class Deck: ObservableObject {
    let item: LibItem
    var queue: [LibItem] = []
    var name = ""
    @Published private(set) var want: Double
    private let audio = Audio.shared

    init(item: LibItem, first: Double) {
        self.item = item
        want = first > 0 ? first : Audio.shared.start(of: item)
    }

    var active: Bool { audio.isMine(item.id) }
    var now: Double { active ? audio.now : want }
    var shown: Double { active ? audio.clock.now : want }
    var total: Double { active && audio.duration > 0 ? audio.duration : Double(item.duration) }
    var running: Bool { active && audio.playing && !audio.loading }

    func toggle() {
        if active { audio.toggle() } else { audio.play(item, queue, name: name, at: want) }
    }

    func seek(_ s: Double) {
        if active { audio.seek(s) } else { want = max(0, total > 0 ? min(total, s) : s) }
    }

    func skip(_ d: Double) { seek(now + d) }

    func rewant() { want = Audio.shared.start(of: item) }

    var source: FollowSource {
        FollowSource(clock: { [weak self] in (self?.now ?? 0, self?.total ?? 0) },
                     playing: { [weak self] in self?.running ?? false },
                     speed: { Double(Audio.shared.rate) })
    }
}

struct AudioPage: View {
    @EnvironmentObject private var shell: Shell
    @EnvironmentObject private var repo: Repo
    @Environment(\.palette) private var p
    let item: LibItem
    let text: String
    let textTitle: String
    let textId: String
    let marks: FollowMarks?
    let formats: [LibItem]
    let series: LibEntry?
    @StateObject private var deck: Deck
    @ObservedObject private var audio = Audio.shared
    @State private var sheet: Pane?
    @State private var after: Pane?

    enum Pane: String, Identifiable { case settings, bookmarks; var id: String { rawValue } }

    init(item: LibItem, text: String, textTitle: String, textId: String, marks: FollowMarks?,
         formats: [LibItem], series: LibEntry?, first: Double) {
        self.item = item
        self.text = text
        self.textTitle = textTitle
        self.textId = textId
        self.marks = marks
        self.formats = formats
        self.series = series
        _deck = StateObject(wrappedValue: Deck(item: item, first: first))
    }

    var body: some View {
        VStack(spacing: 0) {
            VStack(spacing: 0) {
                head
                if formats.count > 1 { FormatTabs(formats: formats, current: item.id).padding(.top, 4) }
            }
            .padding(.horizontal, 16).padding(.top, 4)
            .frame(maxWidth: 760).frame(maxWidth: .infinity)
            if let marks, !text.isEmpty {
                ListenText(item: item, title: textTitle, textId: textId, marks: marks, deck: deck)
            } else {
                plain
            }
            dock
        }
        .background(PageBg())
        .onAppear { feed() }
        .onChange(of: series?.items.count) { _ in feed() }
        .sheet(item: $sheet, onDismiss: { if let a = after { after = nil; sheet = a } }) { which in
            Group {
                switch which {
                case .settings: AudioSettings(deck: deck) { after = .bookmarks; sheet = nil }
                case .bookmarks:
                    BookmarkSheet(itemId: item.id, seconds: Int(deck.now)) { m in deck.seek(Double(m.seconds)) }
                }
            }
            .environment(\.palette, p)
            .environmentObject(repo)
            .environmentObject(shell)
            .presentationDetents([.medium, .large])
        }
    }

    private func feed() {
        deck.queue = (series?.items ?? []).sorted { ($0.createdAt ?? .distantPast) < ($1.createdAt ?? .distantPast) }
        deck.name = series?.title ?? ""
        if deck.active, audio.queue.isEmpty { audio.setQueue(deck.queue, deck.name) }
    }

    private var by: String {
        [item.author.isEmpty ? item.category : item.author, item.broadcast ? item.createdAt.map(Lib.weekdayDate) ?? "" : ""]
            .filter { !$0.isEmpty }.joined(separator: " · ")
    }

    private var head: some View {
        HStack(spacing: 6) {
            GlyphButton(Li.back, "رجوع") { shell.back() }.padding(.leading, -8)
            VStack(alignment: .leading, spacing: 1) {
                Text(item.title).font(.display(size: 16)).foregroundColor(p.b800).lineLimit(1)
                if !by.isEmpty { Text(by).font(.app(size: 12.5)).foregroundColor(p.b600).lineLimit(1) }
            }
            .lead()
            if let u = absURL(item.cover) {
                AsyncImage(url: u) { $0.resizable().scaledToFill() } placeholder: { p.b50 }
                    .frame(width: 40, height: 40).clipShape(RoundedRectangle(cornerRadius: 8))
                    .accessibilityHidden(true)
            }
            if shell.isAdmin || repo.snap?.isAdmin == true {
                GlyphButton(Li.save, "تنزيل الصوت إلى الجهاز") { Task { await Saved.shared.export(item) } }
            }
        }
        .frame(minHeight: 48)
    }

    private var plain: some View {
        ScrollView {
            VStack(spacing: 0) {
                IconTile(mark: Li.wave, tint: p.jade, bg: p.mint, box: 80, size: 40, radius: 24)
                Text("\(item.category.isEmpty ? "تسجيل" : item.category) · فُتح \(arNum(item.hits))")
                    .font(.app(size: 13)).foregroundColor(p.b600).padding(.top, 8).padding(.bottom, 24)
                AboutCard(text: item.description)
            }
            .padding(.horizontal, 16).padding(.top, 48).padding(.bottom, 24)
            .frame(maxWidth: 720).frame(maxWidth: .infinity)
        }
    }

    private var dirty: Bool { audio.rate != 1 || audio.sleep != .off || audio.repeats }

    private var dock: some View {
        VStack(spacing: 0) {
            Rectangle().fill(p.sand200).frame(height: 1)
            VStack(spacing: 4) {
                if deck.active && !audio.failed.isEmpty {
                    Text(audio.failed).font(.app(size: 12)).foregroundColor(p.errFg).lineLimit(1)
                }
                Transport(deck: deck, left: AnyView(gear), right: AnyView(
                    Text(verbatim: audio.rate == 1 ? "" : AudioSettings.rate(audio.rate))
                        .font(.app(size: 12, weight: .bold)).foregroundColor(p.b600)
                ))
            }
            .padding(.horizontal, 12).padding(.vertical, 6)
            .frame(maxWidth: 720).frame(maxWidth: .infinity)
        }
        .background(p.surface.ignoresSafeArea(edges: .bottom))
    }

    private var gear: some View {
        GlyphButton(Li.settings, "إعدادات الصوت") { sheet = .settings }
            .overlay(alignment: .topLeading) {
                if dirty { Circle().fill(p.gold500).frame(width: 8, height: 8).padding(8).allowsHitTesting(false) }
            }
    }
}

struct AboutCard: View {
    @Environment(\.palette) private var p
    let text: String

    var body: some View {
        if !text.isEmpty {
            VStack(alignment: .leading, spacing: 4) {
                Text("نبذة").font(.display(size: 14)).foregroundColor(p.b800)
                Text(text).font(.app(size: 14)).foregroundColor(p.b700).lineSpacing(5)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .padding(14).lead()
            .background(RoundedRectangle(cornerRadius: 16).fill(p.surface.opacity(0.7)))
        }
    }
}

/// شريطُ الموضع وأزرارُ التشغيل — الموضعُ من اليسار كما في كلّ مشغّل.
struct Transport: View {
    @ObservedObject var deck: Deck
    @ObservedObject private var audio = Audio.shared
    @ObservedObject private var clock = Audio.shared.clock
    @Environment(\.palette) private var p
    var left: AnyView? = nil
    var right: AnyView? = nil
    var touched: () -> Void = {}
    @State private var drag: Double?

    init(deck: Deck, left: AnyView? = nil, right: AnyView? = nil, touched: @escaping () -> Void = {}) {
        self.deck = deck
        self.left = left
        self.right = right
        self.touched = touched
    }

    var body: some View {
        let total = deck.total
        let now = drag ?? min(deck.shown, max(total, 1))
        VStack(spacing: 2) {
            HStack(spacing: 0) {
                time(Audio.clock(now))
                Slider(value: Binding(get: { now }, set: { drag = $0 }), in: 0...max(total, 1)) { on in
                    if !on, let d = drag { deck.seek(d); drag = nil; touched() }
                }
                .tint(p.fill600)
                .disabled(total <= 0)
                .accessibilityLabel("موضع التشغيل")
                .accessibilityValue(Audio.clock(now))
                time(total > 0 ? Audio.clock(total) : "—")
            }
            .frame(height: 28)
            HStack(spacing: 0) {
                (right ?? AnyView(Color.clear)).frame(width: 44, height: 44)
                Spacer(minLength: 0)
                jump("−10", "تأخير ١٠ ثوانٍ", -10)
                face.padding(.horizontal, 14)
                jump("+10", "تقديم ١٠ ثوانٍ", 10)
                Spacer(minLength: 0)
                (left ?? AnyView(Color.clear)).frame(width: 44, height: 44)
            }
        }
        .environment(\.layoutDirection, .leftToRight)
    }

    private func time(_ t: String) -> some View {
        Text(verbatim: t).font(.app(size: 11.5, weight: .bold).monospacedDigit()).foregroundColor(p.b600).frame(width: 50)
    }

    private func jump(_ t: String, _ label: String, _ by: Double) -> some View {
        Button { deck.skip(by); touched() } label: {
            Text(verbatim: t).font(.app(size: 13, weight: .bold)).foregroundColor(p.b700)
                .frame(width: 44, height: 44).background(Circle().fill(p.b50))
        }
        .buttonStyle(Pressable())
        .accessibilityLabel(label)
    }

    private var face: some View {
        let on = deck.active && audio.playing
        return Button { deck.toggle(); touched() } label: {
            Group {
                if on && audio.loading { Spinner(size: 28, color: p.onPrimary) } else {
                    Glyph(on ? Li.pause : Li.play, 28, p.onPrimary)
                }
            }
            .frame(width: 54, height: 54).background(Circle().fill(p.primary))
        }
        .buttonStyle(Pressable())
        .accessibilityLabel(on ? "إيقافٌ مؤقّت" : "تشغيل")
    }
}

/// «اقرأ · استمع · الملفّ» — التنقّلُ بين صيغ المادّة الواحدة.
struct FormatTabs: View {
    @EnvironmentObject private var shell: Shell
    @Environment(\.palette) private var p
    let formats: [LibItem]
    let current: String

    var body: some View {
        HStack(spacing: 4) {
            ForEach(formats) { f in
                let on = f.id == current
                let out = f.kind == "link" && !Lib.isVideo(f)
                Button {
                    if on { return }
                    if out { if let u = URL(string: f.linkUrl) { UIApplication.shared.open(u) } } else { shell.replace("/library/" + f.id) }
                } label: {
                    Text(Lib.action(f) + (out ? " ↗" : "")).font(.app(size: 13.5, weight: .bold))
                        .foregroundColor(on ? p.b800 : p.b600)
                        .frame(maxWidth: .infinity, minHeight: 36)
                        .background(RoundedRectangle(cornerRadius: 10).fill(on ? p.surface : .clear))
                        .contentShape(Rectangle())
                }
                .buttonStyle(Pressable())
                .accessibilityAddTraits(on ? .isSelected : [])
            }
        }
        .padding(4)
        .background(RoundedRectangle(cornerRadius: 14).fill(p.b50))
    }
}

// MARK: - النصُّ مع تسجيله

/// زرّا «أ−» و«أ+».
struct SizeButtons: View {
    @Binding var size: CGFloat
    @Environment(\.palette) private var p

    var body: some View {
        HStack(spacing: 0) {
            one(-1, "−", 14, "تصغير الخطّ", -3)
            one(1, "+", 18, "تكبير الخطّ", 6)
        }
    }

    private func one(_ d: Int, _ sign: String, _ s: CGFloat, _ label: String, _ lift: CGFloat) -> some View {
        let next = ReaderPref.step(size, d)
        return Button { size = next; ReaderPref.size = next } label: {
            (Text("أ").font(.app(size: s, weight: .bold))
                + Text(verbatim: sign).font(.app(size: s * 0.72, weight: .bold)).baselineOffset(lift))
                .foregroundColor(p.b700)
                .frame(width: 40, height: 40).contentShape(Rectangle())
        }
        .buttonStyle(Pressable())
        .disabled(next == size)
        .opacity(next == size ? 0.4 : 1)
        .accessibilityLabel(label)
    }
}

struct ListenText: View {
    @EnvironmentObject private var shell: Shell
    @Environment(\.palette) private var p
    let item: LibItem
    let title: String
    let textId: String
    @ObservedObject var marks: FollowMarks
    let deck: Deck
    @State private var size = ReaderPref.size
    @State private var follow = ReaderPref.follow
    @State private var info = false
    @State private var full = Demo.on && Demo.screen == "reading"

    private var blocks: [TextBlock] { marks.paras }

    var body: some View {
        VStack(spacing: 0) {
            VStack(spacing: 0) {
                tools
                Hr(color: p.sand200.opacity(0.7)).padding(.top, 4)
                notes
            }
            .padding(.horizontal, 16).padding(.top, 8)
            .frame(maxWidth: 760).frame(maxWidth: .infinity)
            GeometryReader { g in
                FollowReader(id: item.id, blocks: blocks, size: size, side: max(20, (g.size.width - 720) / 2),
                             footer: item.description.isEmpty ? nil : AnyView(
                                AboutCard(text: item.description).padding(.top, 12)
                                    .environment(\.palette, p).environment(\.layoutDirection, .rightToLeft)),
                             marks: marks, source: deck.source, following: follow,
                             onWord: { go($0) },
                             onSync: { marks.tap(deck.now, $0) })
            }
            .padding(.top, 4)
        }
        .fullScreenCover(isPresented: $full) {
            ReadingMode(item: item, blocks: blocks, marks: marks, deck: deck, size: $size, follow: $follow) { go($0) }
                .environment(\.palette, p)
                .environment(\.layoutDirection, .rightToLeft)
        }
    }

    private func go(_ w: Int) {
        if let t = marks.liveWords?.time(of: w, near: deck.now) { deck.seek(t) }
    }

    private var tools: some View {
        HStack(spacing: 0) {
            Button { if !textId.isEmpty { shell.go("/library/" + textId) } } label: {
                Text(title.isEmpty ? "نصّ الورد" : title).font(.app(size: 12.5, weight: .bold)).foregroundColor(p.b600)
                    .lineLimit(1).padding(.horizontal, 4).frame(minHeight: 40).lead().contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .disabled(textId.isEmpty)
            SizeButtons(size: $size)
            FollowButton(on: $follow)
            if marks.canManage {
                GlyphButton(Li.timer, "ضبط تحرّك النص مع التسجيل لكلّ من يستمع", box: 40,
                            color: marks.syncing ? p.onPrimary : p.b700, bg: marks.syncing ? p.primary : .clear) {
                    if marks.syncing { marks.stopSync() } else { marks.startSync() }
                }
            }
            GlyphButton(Li.maximize, "وضع القراءة — النصّ بملء الشاشة", box: 40) { full = true }
            GlyphButton(Li.info, "كيف يتحرّك النصّ", box: 40, bg: info ? p.b50 : .clear) { info.toggle() }
        }
    }

    @ViewBuilder
    private var notes: some View {
        if info {
            Text(how).font(.app(size: 13)).foregroundColor(p.b700).lineSpacing(4)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.horizontal, 12).padding(.vertical, 8).lead()
                .background(RoundedRectangle(cornerRadius: 12).fill(p.mint.opacity(0.7)))
                .padding(.top, 6)
        }
        if !marks.note.isEmpty && !marks.syncing {
            Text(marks.note).font(.app(size: 12.5, weight: .bold)).foregroundColor(p.b600).lead().padding(.top, 6)
        }
        if marks.syncing { SyncPanel(marks: marks, deck: deck).padding(.top, 8) }
    }

    private var how: String {
        if !follow { return "التمريرُ يدويّ — شغّل «تحريك النصّ» ليتبع النصُّ التسجيل." }
        if marks.worded { return "تتلوّن الكلمةُ التي تُتلى، ويتحرّك النصُّ معها، والمس كلمةً ليذهب التسجيلُ إليها — وإن مرّرتَه بيدك رجع إلى موضع القارئ بعد لحظات." }
        if !marks.shared.isEmpty { return "يتحرّك النصُّ مضبوطاً على التسجيل، والمقطعُ الذي يُتلى مُعلَّمٌ بلونٍ خفيف — وإن مرّرتَه بيدك رجع إلى موضع القارئ بعد لحظات." }
        return "يتحرّك النصُّ مع التسجيل على قدر طوله — فإن سبق القارئَ أو تأخّر عنه فاسحبه بإصبعك إلى موضعه، فيتابع منه."
    }
}

struct FollowButton: View {
    @Binding var on: Bool
    @Environment(\.palette) private var p

    var body: some View {
        GlyphButton(Li.chevronsDown, on ? "إيقاف تحريك النص مع التسجيل" : "تحريك النص مع التسجيل", box: 40,
                    color: on ? p.gold600 : p.b700, bg: on ? p.gold500.opacity(0.15) : .clear) {
            on.toggle()
            ReaderPref.follow = on
        }
    }
}

struct SyncPanel: View {
    @ObservedObject var marks: FollowMarks
    let deck: Deck
    @Environment(\.palette) private var p

    var body: some View {
        let d = marks.draft ?? []
        VStack(alignment: .leading, spacing: 4) {
            Text("ضبط تحرّك النصّ مع التسجيل").font(.app(size: 12, weight: .bold)).foregroundColor(p.gold600)
            Text("شغّل التسجيل، ثمّ المس في النصّ الكلمةَ التي يقرؤها القارئ كلّما بدأ مقطعاً — وبخاصّةٍ بعد العبارات المكرّرة. فيُضبط النصُّ عندها، ويجري بين العلامات على قدرها. ثمّ احفظ ليتحرّك هكذا عند كلّ من يستمع.")
                .font(.app(size: 12)).foregroundColor(p.b500).fixedSize(horizontal: false, vertical: true)
            if marks.worded {
                Text("ولهذا التسجيل مزامنةٌ بالكلمة، وبها يجري النصّ — فهذه العلاماتُ للنسخ القديمة من التطبيق.")
                    .font(.app(size: 12, weight: .bold)).foregroundColor(p.b600).fixedSize(horizontal: false, vertical: true)
            }
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 6) {
                    if d.isEmpty { Text("لا علاماتِ بعد.").font(.app(size: 12)).foregroundColor(p.b400).frame(height: 32) }
                    ForEach(Array(d.enumerated()), id: \.offset) { i, m in chip(i, m) }
                }
            }
            .padding(.top, 4)
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    key(marks.saving ? "يُحفظ…" : "حفظ للجميع", main: true, ok: !marks.saving) { Task { await marks.save() } }
                    key("↶ تراجع", ok: marks.canUndo && !marks.saving) { marks.undo() }
                    key("مسح الكلّ", ok: !d.isEmpty && !marks.saving) { marks.clearAll() }
                    key("إلغاء", ok: !marks.saving) { marks.stopSync() }
                }
            }
            .padding(.top, 8)
            if !marks.note.isEmpty { Text(marks.note).font(.app(size: 12, weight: .bold)).foregroundColor(p.errFg) }
        }
        .padding(12).lead()
        .flat(p.gold500.opacity(0.05), radius: 12, line: p.gold500.opacity(0.4))
    }

    private func chip(_ i: Int, _ m: FollowMarks.Point) -> some View {
        let t = Audio.clock(m.t)
        return HStack(spacing: 0) {
            Button { deck.seek(max(0, m.t - 3)) } label: {
                Text(verbatim: t).font(.app(size: 12, weight: .bold)).foregroundColor(p.b700).frame(height: 32)
            }
            .accessibilityLabel("علامة \(t): \(marks.snippet(m.c)) — اضغط لتسمع ما قبلها")
            GlyphButton(Ic.close, "حذف علامة \(t)", size: 12, box: 32, color: p.b400) { marks.remove(i) }
        }
        .padding(.leading, 10).padding(.trailing, 2)
        .background(Capsule().fill(p.surface))
    }

    private func key(_ label: String, main: Bool = false, ok: Bool, _ run: @escaping () -> Void) -> some View {
        Button(action: run) {
            Text(label).font(.app(size: 12, weight: .bold)).foregroundColor(main ? p.onPrimary : p.b700)
                .padding(.horizontal, 12).frame(height: 36)
                .background(RoundedRectangle(cornerRadius: 12).fill(main ? p.primary : p.b50))
        }
        .buttonStyle(Pressable())
        .disabled(!ok)
        .opacity(ok ? 1 : 0.5)
    }
}

// MARK: - وضعُ القراءة: النصُّ بملء الشاشة، ولا تنطفئ

struct ReadingMode: View {
    @Environment(\.palette) private var p
    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceMotion) private var still
    let item: LibItem
    let blocks: [TextBlock]
    let marks: FollowMarks
    let deck: Deck
    @Binding var size: CGFloat
    @Binding var follow: Bool
    let onWord: (Int) -> Void
    @State private var chrome = true
    @State private var awake = true
    @State private var turn = 0

    var body: some View {
        ZStack {
            PageBg()
            ReadingFrame(color: p.gold500).ignoresSafeArea().allowsHitTesting(false).accessibilityHidden(true)
            GeometryReader { g in
                FollowReader(id: item.id + "-full", blocks: blocks, size: size, side: max(24, (g.size.width - 720) / 2),
                             top: 64, bottom: 150,
                             footer: AnyView(Text("❊").font(.app(size: size * 0.8)).foregroundColor(p.gold500)
                                .frame(maxWidth: .infinity).padding(.top, 32)),
                             marks: marks, source: deck.source, following: follow, bar: false,
                             onWord: { onWord($0); show() },
                             onTap: { if chrome { set(false) } else { show() } })
            }
            VStack(spacing: 0) {
                if chrome { bar.transition(.move(edge: .top).combined(with: .opacity)) }
                Spacer(minLength: 0)
                if chrome {
                    Transport(deck: deck) { show() }
                        .padding(.horizontal, 12).padding(.top, 6).padding(.bottom, 8)
                        .flat(p.surface.opacity(0.95), line: p.sand200)
                        .shadow(color: .black.opacity(0.12), radius: 8, y: 3)
                        .frame(maxWidth: 640)
                        .padding(12)
                        .transition(.move(edge: .bottom).combined(with: .opacity))
                }
            }
        }
        .statusBarHidden(!chrome)
        .persistentSystemOverlays(chrome ? .automatic : .hidden)
        .onAppear { UIApplication.shared.isIdleTimerDisabled = awake; show() }
        .onDisappear { UIApplication.shared.isIdleTimerDisabled = false }
    }

    private func set(_ on: Bool) {
        if still { chrome = on } else { withAnimation(.easeOut(duration: 0.3)) { chrome = on } }
    }

    /// تظهر الأدواتُ ثمّ تختفي بعد أربع ثوانٍ ما دام التسجيلُ يعمل.
    private func show() {
        set(true)
        turn += 1
        let my = turn
        DispatchQueue.main.asyncAfter(deadline: .now() + 4) {
            if my == turn && deck.running { set(false) }
        }
    }

    private var bar: some View {
        HStack(spacing: 0) {
            GlyphButton(Ic.close, "الخروج من وضع القراءة", box: 40) { dismiss() }
            Text(item.title).font(.app(size: 13, weight: .bold)).foregroundColor(p.b700).lineLimit(1)
                .frame(maxWidth: .infinity).padding(.horizontal, 4)
            GlyphButton(Li.sun, awake ? "السماح للشاشة بأن تنطفئ" : "إبقاء الشاشة مضيئة", box: 40,
                        color: awake ? p.gold600 : p.b700, bg: awake ? p.gold500.opacity(0.15) : .clear) {
                awake.toggle()
                UIApplication.shared.isIdleTimerDisabled = awake
                show()
            }
            FollowButton(on: $follow)
            SizeButtons(size: $size)
        }
        .padding(.horizontal, 12).padding(.top, 8).padding(.bottom, 6)
        .background((p.dark ? p.sand50 : Color(hex: 0xFBF8F0)).opacity(0.95).ignoresSafeArea(edges: .top))
    }
}

/// إطارُ القراءة: حدٌّ ذهبيٌّ خفيفٌ ونجمةٌ ثمانيّةٌ في كلّ ركن.
struct ReadingFrame: View {
    let color: Color

    var body: some View {
        Canvas { c, size in
            let r = CGRect(origin: .zero, size: size).insetBy(dx: 8, dy: 8)
            c.stroke(Path(roundedRect: r, cornerRadius: 22), with: .color(color.opacity(0.2)), lineWidth: 1)
            let k: CGFloat = 1.5
            for x in [CGFloat(16), size.width - 16] {
                for y in [CGFloat(16), size.height - 16] {
                    let sq = Path(CGRect(x: -18 * k, y: -18 * k, width: 36 * k, height: 36 * k))
                    let move = CGAffineTransform(translationX: x, y: y)
                    let ink = GraphicsContext.Shading.color(color.opacity(0.16))
                    c.stroke(sq.applying(move), with: ink, lineWidth: 1.8)
                    c.stroke(sq.applying(move.rotated(by: .pi / 4)), with: ink, lineWidth: 1.8)
                    c.stroke(Path(ellipseIn: CGRect(x: x - 8 * k, y: y - 8 * k, width: 16 * k, height: 16 * k)), with: ink, lineWidth: 1.8)
                }
            }
        }
    }
}

// MARK: - النوافذ

struct AudioSettings: View {
    @ObservedObject var deck: Deck
    let bookmark: () -> Void
    @ObservedObject private var audio = Audio.shared
    @ObservedObject private var saved = Saved.shared
    @Environment(\.palette) private var p

    static func rate(_ r: Float) -> String { String(format: "%g×", r) }

    var body: some View {
        SheetBox(title: "إعدادات الصوت") {
            h("سرعة التشغيل")
            Flow {
                ForEach(Audio.speeds.reversed(), id: \.self) { r in chip(Self.rate(r), audio.rate == r) { audio.setRate(r) } }
            }
            .padding(.top, 8)
            HStack(spacing: 6) { Glyph(Li.moon, 16); h(sleepText) }.padding(.top, 20)
            Flow {
                chip("بلا مؤقّت", audio.sleep == .off) { audio.setSleep(0) }
                ForEach(Audio.sleeps, id: \.self) { m in chip("\(arNum(m)) د", false) { audio.setSleep(m) } }
                chip("بآخر التسجيل", audio.sleep == .end) { audio.setSleep(-1) }
            }
            .padding(.top, 8)
            Flow(spacing: 8, lineSpacing: 8) {
                chip("تكرار التشغيل", audio.repeats, Li.repeat) { audio.setRepeats(!audio.repeats) }
                chip("علامة", false, Li.mark, bookmark)
            }
            .padding(.top, 20)
            h("تقديمٌ وتأخير").padding(.top, 20)
            HStack(spacing: 8) {
                chip("+30", false) { deck.skip(30) }.accessibilityLabel("تقديم ٣٠ ثانية")
                chip("−30", false) { deck.skip(-30) }.accessibilityLabel("تأخير ٣٠ ثانية")
            }
            .padding(.top, 8)
            more
        }
    }

    @ViewBuilder
    private var more: some View {
        if deck.active, audio.queue.count > 1 { queue.padding(.top, 20) }
        h("في هذا الجهاز").padding(.top, 20)
        let run = saved.running[deck.item.id]
        let has = Saved.file(deck.item) != nil
        chip(run.map { "يُحمَّل \(arNum($0))٪" } ?? (has ? "محمّلة — احذفها من الجهاز" : "حمّلها لتُسمع بلا شبكة"), false, has ? Li.check : Li.save) {
            if run != nil { return }
            if has { saved.remove(deck.item) } else {
                Task { let why = await saved.fetch(deck.item); if !why.isEmpty { Toast.show(why) } }
            }
        }
        .padding(.top, 8)
    }

    private func h(_ t: String) -> some View { Text(t).font(.app(size: 13, weight: .bold)).foregroundColor(p.b700) }

    private func chip(_ t: String, _ on: Bool, _ mark: Mark? = nil, _ run: @escaping () -> Void) -> some View {
        Choice(label: t, on: on, mark: mark, height: 40, radius: 12, size: 13.5, tap: run)
    }

    private var sleepText: String {
        switch audio.sleep {
        case .off: return "مؤقّت النوم"
        case .end: return "يسكت بآخره"
        case .at: return "يسكت بعد \(arNum(audio.sleepLeft)) د"
        }
    }

    private var queue: some View {
        let n = audio.queue.count
        let at = audio.queue.firstIndex { $0.id == audio.itemId } ?? 0
        return VStack(spacing: 4) {
            HStack {
                Text("\(audio.queueName) — \(arNum(at + 1)) من \(arNum(n))").font(.app(size: 13, weight: .bold)).foregroundColor(p.b700).lineLimit(1)
                Spacer(minLength: 0)
                HStack(spacing: 0) {
                    GlyphButton(Li.prev, "السابقة") { audio.skipTrack(-1) }.disabled(at == 0).opacity(at == 0 ? 0.35 : 1)
                    GlyphButton(Li.next, "التالية") { audio.skipTrack(1) }.disabled(at >= n - 1).opacity(at >= n - 1 ? 0.35 : 1)
                }
                .environment(\.layoutDirection, .leftToRight)
            }
            Toggle(isOn: Binding(get: { audio.auto }, set: { audio.setAuto($0) })) {
                Text("تابِع إلى التي تليها وحدَها").font(.app(size: 13)).foregroundColor(p.b700)
            }
            .tint(p.primary)
        }
        .padding(12)
        .background(RoundedRectangle(cornerRadius: 16).fill(p.sand50))
    }
}

/// العلاماتُ في مادّة: يضعها حيث هو، ويرجع إليها.
struct BookmarkSheet: View {
    @Environment(\.palette) private var p
    @Environment(\.dismiss) private var dismiss
    let itemId: String
    var page = 0
    var seconds = 0
    var pct: Double = 0
    let jump: (LibBookmark) -> Void
    @State private var list: [LibBookmark] = []
    @State private var note = ""
    @State private var busy = false

    var body: some View {
        SheetBox(title: "العلامات") {
            (Text("ضع علامةً: ").foregroundColor(p.b700)
                + Text(LibBookmark.place(page: page, seconds: seconds, pct: pct)).font(.app(size: 14, weight: .bold)).foregroundColor(p.b800))
                .font(.app(size: 14))
            HStack(spacing: 8) {
                Field(hint: "كلمةٌ تذكّرك بها (اختياريّ)", text: $note, max: 200)
                SolidButton(label: "ضعها", height: 48, busy: busy) { Task { await add() } }
            }
            .padding(.top, 8)
            if !list.isEmpty {
                VStack(spacing: 0) {
                    ForEach(list) { m in
                        if m.id != list.first?.id { Hr() }
                        row(m)
                    }
                }
                .flat()
                .padding(.top, 20)
            }
        }
        .task { await load() }
    }

    private func row(_ m: LibBookmark) -> some View {
        HStack(spacing: 0) {
            Button { dismiss(); jump(m) } label: {
                VStack(alignment: .leading, spacing: 2) {
                    Text(m.note.isEmpty ? m.place : m.note).font(.app(size: 15, weight: .bold)).foregroundColor(p.b800).lineLimit(1)
                    if !m.note.isEmpty { Text(m.place).font(.app(size: 13)).foregroundColor(p.b600) }
                }
                .padding(.horizontal, 14).padding(.vertical, 8)
                .frame(minHeight: 52).lead().contentShape(Rectangle())
            }
            .buttonStyle(Pressable())
            GlyphButton(Ic.close, "احذف العلامة: \(m.note.isEmpty ? m.place : m.note)", size: 16, color: p.b600) {
                list.removeAll { $0.id == m.id }
                Task { _ = try? await Net.send("DELETE", "/api/library/bookmarks?id=\(m.id)") }
            }
        }
    }

    private func load() async {
        if Demo.on { return }
        if let o = try? await Net.get("/api/library/bookmarks?item=\(itemId)") { list = LibBookmark.list(o) }
    }

    private func add() async {
        busy = true
        defer { busy = false }
        do {
            let o = try await Net.send("POST", "/api/library/bookmarks", [
                "library_id": itemId, "note": note.trimmingCharacters(in: .whitespacesAndNewlines),
                "page": page, "seconds": seconds, "pct": pct,
            ])
            guard let m = o.obj("bookmark") else { return }
            list = (list + [LibBookmark.one(m)]).sorted { ($0.page, $0.seconds, $0.pct) < ($1.page, $1.seconds, $1.pct) }
            note = ""
        } catch {
            Toast.show(Net.message(error))
        }
    }
}
