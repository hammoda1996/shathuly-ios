import SwiftUI
import UIKit
import WebKit

// MARK: - بطاقاتُ المكتبة وسطورُها — كـ`LibraryParts.kt` في أندرويد

let deepGreen = Color(hex: 0x25523E)

/// ألوانُ القائمة «⋯» وأفعالُها تأتي من الشاشة.
struct LibActs {
    let menu: (LibEntry) -> AnyView
    let openSeries: (String) -> Void
    let open: (LibItem) -> Void
}

/// شريطُ التقدّم: ذهبيٌّ على أخضرَ فاتح.
struct PctTrack: View {
    @Environment(\.palette) private var p
    let value: Double
    var height: CGFloat = 4
    var fill: Color? = nil
    var bed: Color? = nil

    var body: some View {
        GeometryReader { g in
            ZStack(alignment: .leading) {
                Capsule().fill(bed ?? p.b100)
                Capsule().fill(fill ?? p.fillGold).frame(width: max(height, g.size.width * min(1, max(0, value))))
            }
        }
        .frame(height: height)
        .accessibilityHidden(true)
    }
}

/// زرُّ تشغيلٍ في سطره — يتبع المشغّل.
struct QuickPlay: View {
    @ObservedObject private var audio = Audio.shared
    @Environment(\.palette) private var p
    let item: LibItem
    var queue: [LibItem] = []
    var name = ""
    var box: CGFloat = 48

    var body: some View {
        let mine = audio.isMine(item.id)
        let on = mine && audio.playing
        Button {
            if mine { audio.toggle() } else { audio.play(item, queue, name: name, at: 0) }
        } label: {
            Group {
                if on && audio.loading { Spinner(size: 20, color: p.onPrimary) } else {
                    Glyph(on ? Li.pause : Li.play, 20, mine ? p.onPrimary : p.fill600)
                }
            }
            .frame(width: box, height: box)
            .background(Circle().fill(mine ? p.primary : p.b50))
        }
        .buttonStyle(Pressable())
        .accessibilityLabel(on ? "إيقافٌ مؤقّت: \(item.title)" : "تشغيل: \(item.title)")
    }
}

/// غلافُ الكتاب: صورتُه أو صفحتُه الأولى، وتحتهما غلافٌ أخضرُ بإطارٍ ذهبيّ.
struct BookCover: View {
    @Environment(\.palette) private var p
    let item: LibItem
    var width: CGFloat? = nil
    var plain = false

    private var src: String {
        if !item.cover.isEmpty { return item.cover }
        guard item.kind == "pdf" else { return "" }
        let file = (item.fileUrl.components(separatedBy: "/").last ?? "").components(separatedBy: "?")[0]
        let safe = file.addingPercentEncoding(withAllowedCharacters: .alphanumerics) ?? ""
        return safe.isEmpty ? "" : "/api/pdf/\(safe)?p=1&w=cover"
    }

    var body: some View {
        let gold = Color(hex: 0xD6B780)
        Color.clear
            .aspectRatio(3 / 4, contentMode: .fit)
            .frame(width: width)
            .overlay {
                ZStack {
                    deepGreen
                    ZStack {
                        RoundedRectangle(cornerRadius: 4).stroke(gold.opacity(0.7), lineWidth: 1)
                        RoundedRectangle(cornerRadius: 3).stroke(gold.opacity(0.35), lineWidth: 1).padding(3)
                        if plain { Glyph(Li.book, 20, Color(hex: 0xE8CEA0)) } else {
                            Text(item.title).font(.display(size: 12)).foregroundColor(.white).lineSpacing(3)
                                .multilineTextAlignment(.center).lineLimit(4).padding(8)
                        }
                    }
                    .padding(plain ? 3 : 7)
                    if let u = absURL(src) {
                        AsyncImage(url: u) { $0.resizable().scaledToFill() } placeholder: { Color.clear }
                    }
                }
            }
            .clipShape(RoundedRectangle(cornerRadius: 8))
            .overlay(RoundedRectangle(cornerRadius: 8).stroke(p.sand200, lineWidth: 1))
            .accessibilityHidden(true)
    }
}

/// صورةُ المقطع وعليها زرُّ التشغيل ومدّتُه.
struct VideoThumb: View {
    let item: LibItem
    var width: CGFloat? = nil
    var big = false

    var body: some View {
        let list = Lib.isPlaylist(item)
        Color.clear
            .aspectRatio(16 / 9, contentMode: .fit)
            .frame(width: width)
            .overlay {
                ZStack {
                    deepGreen
                    if let u = absURL(item.cover.isEmpty ? item.thumb : item.cover) {
                        AsyncImage(url: u) { $0.resizable().scaledToFill() } placeholder: { Color.clear }
                    }
                    Glyph(Li.play, big ? 32 : 18, .white)
                        .frame(width: big ? 64 : 36, height: big ? 64 : 36)
                        .background(Circle().fill(Color.black.opacity(0.55)))
                }
            }
            .overlay(alignment: .bottomTrailing) {
                if list || item.duration > 0 {
                    Text(verbatim: list ? "قائمة" : Audio.clock(Double(item.duration)))
                        .font(.app(size: 11, weight: .bold)).foregroundColor(.white)
                        .padding(.horizontal, 6).padding(.vertical, 2)
                        .background(RoundedRectangle(cornerRadius: 6).fill(Color.black.opacity(0.75)))
                        .padding(4)
                }
            }
            .clipShape(RoundedRectangle(cornerRadius: big ? 16 : 12))
            .accessibilityHidden(true)
    }
}

/// سطورٌ في لوحةٍ واحدةٍ بينها خطوطٌ خفيفة.
struct RowPanel<Data: RandomAccessCollection, Row: View>: View where Data.Element: Identifiable {
    let items: Data
    @ViewBuilder let row: (Data.Element) -> Row

    var body: some View {
        let first = items.first?.id
        LazyVStack(spacing: 0) {
            ForEach(items) { i in
                VStack(spacing: 0) {
                    if i.id != first { Hr() }
                    row(i)
                }
            }
        }
        .flat()
    }
}

/// عنوانُ المادّة: نجمةُ المحفوظ، و«جديد».
struct LibTitle: View {
    @Environment(\.palette) private var p
    let text: String
    var fav = false
    var fresh = false
    var size: CGFloat = 15

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 6) {
            (Text(fav ? "★ " : "").foregroundColor(p.gold500) + Text(text).foregroundColor(p.b800))
                .font(.app(size: size, weight: .bold)).lineLimit(2)
                .multilineTextAlignment(.leading)
                .fixedSize(horizontal: false, vertical: true)
            if fresh {
                Text("جديد").font(.app(size: 11, weight: .bold)).foregroundColor(p.b800)
                    .padding(.horizontal, 8).padding(.vertical, 1)
                    .background(Capsule().fill(p.gold500.opacity(0.15)))
            }
        }
    }
}

/// سطرُ المادّة في القوائم كلِّها.
struct LibRow: View {
    @EnvironmentObject private var shell: Shell
    @ObservedObject private var saved = Saved.shared
    @Environment(\.palette) private var p
    let entry: LibEntry
    let acts: LibActs
    var tools = true
    /// عنوانٌ وصفٌّ للحلقة في سلسلتها
    var episode: (order: [LibItem], name: String)? = nil

    private var it: LibItem { entry.lead }

    var body: some View {
        HStack(alignment: entry.type == .work ? .top : .center, spacing: 12) {
            face
            VStack(alignment: .leading, spacing: 2) {
                LibTitle(text: episode == nil ? entry.title : it.createdAt.map(Lib.weekdayDate) ?? it.title,
                         fav: entry.favorite, fresh: fresh)
                meta.font(.app(size: 13)).foregroundColor(p.b600).fixedSize(horizontal: false, vertical: true)
                if let bar { PctTrack(value: max(0.03, bar)).padding(.top, 5) }
                if entry.type == .work { formats }
            }
            .lead()
            if tools { acts.menu(entry) }
        }
        .padding(.leading, 12).padding(.trailing, 4).padding(.vertical, 10)
        .contentShape(Rectangle())
        .onTapGesture { tap() }
        .accessibilityElement(children: .contain)
        .accessibilityAction { tap() }
    }

    private func tap() { if entry.type == .series { acts.openSeries(it.id) } else { acts.open(it) } }

    private var fresh: Bool {
        if entry.type == .series { return Lib.fresh(entry.latest) }
        if entry.type == .work { return false }
        return (episode != nil || it.broadcast) && Lib.fresh(it.createdAt)
    }

    @ViewBuilder
    private var face: some View {
        switch entry.type {
        case .series: IconTile(mark: Li.wave, tint: .white, bg: deepGreen, box: 48, size: 20, radius: 12)
        case .work: IconTile(mark: Li.text, tint: p.fill600, bg: p.b50, box: 48, size: 20, radius: 12)
        case .single:
            if it.kind == "audio" { QuickPlay(item: it, queue: episode?.order ?? [], name: episode?.name ?? "") }
            else if Lib.isVideo(it) { VideoThumb(item: it, width: 104) }
            else if it.kind == "pdf" { BookCover(item: it, width: 48, plain: true) }
            else { IconTile(mark: it.kind == "text" ? Li.text : Li.link, tint: p.fill600, bg: p.b50, box: 48, size: 20, radius: 12) }
        }
    }

    private var bar: Double? {
        switch entry.type {
        case .series:
            let part = entry.items.reduce(0) { $0 + Lib.pct($1) } / Double(entry.items.count)
            return part > 0.02 && part < Lib.doneAt ? part : nil
        case .work: return nil
        case .single: return Lib.started(it) && Lib.pct(it) > 0 ? Lib.pct(it) : nil
        }
    }

    private func done(_ t: String) -> Text { Text("✓ " + t).bold().foregroundColor(p.b700) }

    private var meta: Text {
        var parts: [Text] = []
        func add(_ s: String) { if !s.isEmpty { parts.append(Text(s)) } }
        switch entry.type {
        case .series:
            let heard = entry.items.filter(Lib.done).count
            add(Lib.episodes(entry.items.count))
            add("آخرها \(Lib.dayMonth(entry.latest))")
            if heard == entry.items.count { parts.append(done("سمعتَها كلَّها")) } else if heard > 0 { add("سمعتَ \(arNum(heard))") }
        case .work:
            add(entry.author.isEmpty ? entry.category : entry.author)
            add(entry.items.map(Lib.whereLeft).first { !$0.isEmpty } ?? "")
        case .single:
            let length = it.duration > 0 ? "\u{2066}\(Audio.clock(Double(it.duration)))\u{2069}" : ""
            if it.kind == "audio" {
                if episode == nil { add(it.broadcast ? it.createdAt.map(Lib.weekdayDate) ?? "" : it.author) }
                add(length)
            } else if Lib.isVideo(it) { add(it.author.isEmpty ? it.category : it.author) }
            else if it.kind == "pdf" { add(it.author); add(Lib.readingSize(it)) }
            else { add(Lib.cat(it)); add(Lib.readingSize(it)) }
            if !Lib.isVideo(it) { if Lib.done(it) { parts.append(done("أتممتَها")) } else { add(Lib.whereLeft(it)) } }
            if parts.isEmpty { add(Lib.label(it)) }
            if let n = saved.running[it.id] { add("يُحمَّل \(arNum(n))٪") }
        }
        return parts.enumerated().reduce(Text("")) { $1.offset == 0 ? $1.element : $0 + Text(" · ") + $1.element }
    }

    private var formats: some View {
        Flow(spacing: 6, lineSpacing: 6) {
            ForEach(entry.items) { f in
                Button { acts.open(f) } label: {
                    Text(Lib.action(f)).font(.app(size: 13, weight: .bold)).foregroundColor(p.b700)
                        .padding(.horizontal, 12).frame(height: 36)
                        .background(RoundedRectangle(cornerRadius: 8).fill(p.b50))
                }
                .buttonStyle(Pressable())
                .accessibilityLabel("\(Lib.action(f)): \(entry.title)")
            }
        }
        .padding(.top, 5)
    }
}

/// كتابٌ في الشبكة.
struct BookCard: View {
    @Environment(\.palette) private var p
    let entry: LibEntry
    let acts: LibActs

    var body: some View {
        let it = entry.lead
        VStack(alignment: .leading, spacing: 0) {
            BookCover(item: it)
            if Lib.started(it), Lib.pct(it) > 0 { PctTrack(value: max(0.03, Lib.pct(it))).padding(.top, 6) }
            LibTitle(text: entry.title, fav: entry.favorite, size: 14).padding(.top, 6)
            Group {
                if Lib.done(it) { Text("✓ أتممتَه").bold().foregroundColor(p.b700) } else {
                    Text([it.author, Lib.readingSize(it), it.category].first { !$0.isEmpty } ?? "")
                }
            }
            .font(.app(size: 13)).foregroundColor(p.b600).lineLimit(1).padding(.top, 4)
        }
        .contentShape(Rectangle())
        .onTapGesture { acts.open(it) }
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isButton)
        .overlay(alignment: .topTrailing) {
            acts.menu(entry).scaleEffect(0.82)
                .background(Circle().fill(p.surface.opacity(0.95)).frame(width: 36, height: 36))
        }
    }
}

/// مقطعٌ في الشبكة.
struct VideoCard: View {
    @Environment(\.palette) private var p
    let entry: LibEntry
    let acts: LibActs

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            VideoThumb(item: entry.lead)
            HStack(alignment: .top, spacing: 0) {
                VStack(alignment: .leading, spacing: 2) {
                    LibTitle(text: entry.title, fav: entry.favorite, size: 14)
                    Text(entry.author.isEmpty ? entry.category : entry.author).font(.app(size: 13)).foregroundColor(p.b600).lineLimit(1)
                }
                .lead()
                acts.menu(entry)
            }
        }
        .contentShape(Rectangle())
        .onTapGesture { acts.open(entry.lead) }
        .accessibilityAction { acts.open(entry.lead) }
    }
}

// MARK: - نافذةُ التصفية والترتيب

struct FilterSheet: View {
    @Environment(\.palette) private var p
    @Environment(\.dismiss) private var dismiss
    let base: [LibEntry]
    let term: String
    @State var f: Lib.Filters
    @State var by: String
    let done: (Lib.Filters, String) -> Void

    var body: some View {
        let n = Lib.filter(base, f, term).count
        SheetBox(title: "التصفية والترتيب", foot: AnyView(
            HStack(spacing: 8) {
                OutlineButton(label: "امسح", wide: false) { f = Lib.Filters(); by = "new" }
                SolidButton(label: n > 0 ? "اعرض \(Lib.resultsWord(n))" : "لا نتائج بهذه الشروط", height: 48, wide: true) {
                    done(f, by)
                    dismiss()
                }
            }
        )) {
            let kinds = Lib.kinds.filter { k in k.id.isEmpty || !Lib.filter(base, Lib.Filters(kind: k.id), "").isEmpty }
            let topics = Lib.topics(base)
            let authors = Lib.authors(base)
            group("الترتيب", first: true) { chips(Lib.sorts, by) { by = $0 } }
            if kinds.count > 2 { group("النوع") { chips(kinds, f.kind) { f.kind = $0 } } }
            if topics.count > 1 {
                group("الموضوع") {
                    select(f.topic.isEmpty ? "كلّ الموضوعات" : f.topic, $f.topic,
                           [Lib.Pick(id: "", label: "كلّ الموضوعات")] + topics.map { Lib.Pick(id: $0, label: $0) }, "الموضوع")
                }
            }
            if authors.count > 1 {
                group("المؤلّف أو المتحدّث") {
                    select(authors.first { $0.key == f.author }.map { "\($0.name) (\(arNum($0.count)))" } ?? "الجميع", $f.author,
                           [Lib.Pick(id: "", label: "الجميع")] + authors.map { Lib.Pick(id: $0.key, label: "\($0.name) (\(arNum($0.count)))") },
                           "المؤلّف أو المتحدّث")
                }
            }
            group("تاريخ الإضافة") { chips(Lib.periods, f.period) { f.period = $0 } }
            if f.period == "range" {
                VStack(spacing: 8) {
                    DatePicker("من", selection: Binding(get: { f.from ?? Date() }, set: { f.from = $0 }), displayedComponents: .date)
                    DatePicker("إلى", selection: Binding(get: { f.to ?? Date() }, set: { f.to = $0 }), displayedComponents: .date)
                }
                .font(.app(size: 14, weight: .bold)).foregroundColor(p.b700)
                .environment(\.locale, Locale(identifier: "ar@calendar=gregorian"))
                .padding(.top, 12)
            }
        }
    }

    private func group<C: View>(_ title: String, first: Bool = false, @ViewBuilder _ c: () -> C) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(title).font(.app(size: 14, weight: .bold)).foregroundColor(p.b800)
            c()
        }
        .padding(.top, first ? 0 : 20)
    }

    private func chips(_ list: [Lib.Pick], _ at: String, _ pick: @escaping (String) -> Void) -> some View {
        Flow(spacing: 8, lineSpacing: 8) {
            ForEach(list) { k in Choice(label: k.label, on: k.id == at) { pick(k.id) } }
        }
    }

    private func select(_ value: String, _ at: Binding<String>, _ list: [Lib.Pick], _ title: String) -> some View {
        Menu {
            Picker(title, selection: at) { ForEach(list) { Text($0.label).tag($0.id) } }
        } label: {
            HStack {
                Text(value).font(.app(size: 14)).foregroundColor(p.b800).lineLimit(1)
                Spacer(minLength: 8)
                Glyph(Ic.down, 18, p.b600)
            }
            .padding(.horizontal, 14).frame(minHeight: 48)
            .flat(radius: 12, line: p.b200)
        }
        .accessibilityLabel("\(title): \(value)")
    }
}

// MARK: - المقطعُ في صفحته

/// يُشاهد في مكانه — كـ`VideoPage.kt`.
struct VideoPage: View {
    @EnvironmentObject private var repo: Repo
    @Environment(\.palette) private var p
    let item: LibItem
    let formats: [LibItem]
    @State private var playing = false

    var body: some View {
        let ref = YouTubeRef.of(item.linkUrl)
        VStack(alignment: .leading, spacing: 0) {
            if formats.count > 1 { FormatTabs(formats: formats, current: item.id).padding(.bottom, 12) }
            if let ref {
                if playing {
                    YouTubeBox(embed: ref.embed) { state, seconds in heard(state, seconds, single: !ref.video.isEmpty) }
                        .aspectRatio(16 / 9, contentMode: .fit)
                        .background(Color.black)
                        .clipShape(RoundedRectangle(cornerRadius: 16))
                } else {
                    Button {
                        if Audio.shared.playing { Audio.shared.pause() }
                        playing = true
                    } label: { VideoThumb(item: item, big: true) }
                        .buttonStyle(Pressable())
                        .accessibilityLabel("شغّل: \(item.title)")
                }
            }
            Text(item.title).font(.display(size: 18)).foregroundColor(p.b800).lineSpacing(4)
                .fixedSize(horizontal: false, vertical: true).padding(.top, 14)
            Text([item.author, "\(Lib.cat(item)) · فُتحت \(arNum(item.hits))"].filter { !$0.isEmpty }.joined(separator: " · "))
                .font(.app(size: 13)).foregroundColor(p.b600).padding(.top, 4)
            OutlineButton(label: ref == nil ? "افتح الرابط ↗" : "في يوتيوب ↗", height: 44, wide: false) {
                if let u = URL(string: item.linkUrl), u.scheme?.hasPrefix("http") == true { UIApplication.shared.open(u) }
            }
            .padding(.top, 12)
            AboutCard(text: item.description).padding(.top, 16)
        }
        .lead()
    }

    private func heard(_ state: Int, _ seconds: Int, single: Bool) {
        if state == 1, Audio.shared.playing { Audio.shared.pause() }
        guard single, seconds > 0, item.duration == 0 else { return }
        repo.patchItem(item.id) { $0.duration = seconds }
        if !Demo.on { Task { _ = try? await Net.send("POST", "/api/library/\(item.id)/duration", ["seconds": seconds]) } }
    }
}

struct YouTubeBox: UIViewRepresentable {
    let embed: String
    let info: (Int, Int) -> Void

    func makeCoordinator() -> Watch { Watch(info) }

    func makeUIView(context: Context) -> WKWebView {
        let c = WKWebViewConfiguration()
        c.allowsInlineMediaPlayback = true
        c.mediaTypesRequiringUserActionForPlayback = []
        c.userContentController.add(context.coordinator, name: "app")
        let v = WKWebView(frame: .zero, configuration: c)
        v.isOpaque = false
        v.backgroundColor = .black
        v.scrollView.isScrollEnabled = false
        v.navigationDelegate = context.coordinator
        let html = """
        <!doctype html><meta name="viewport" content="width=device-width"><style>html,body{margin:0;height:100%;background:#000}iframe{border:0;width:100%;height:100%;display:block}</style>
        <iframe id="f" src="\(embed)" allow="autoplay; encrypted-media; picture-in-picture; fullscreen" allowfullscreen referrerpolicy="strict-origin-when-cross-origin"></iframe>
        <script>var f=document.getElementById('f'),o='https://www.youtube-nocookie.com';
        f.onload=function(){f.contentWindow.postMessage(JSON.stringify({event:'listening',id:'v',channel:'widget'}),o)};
        addEventListener('message',function(e){if(e.origin!==o||e.source!==f.contentWindow)return;try{var i=(typeof e.data==='string'?JSON.parse(e.data):e.data).info||{};webkit.messageHandlers.app.postMessage([+i.playerState||0,Math.round(+i.duration||0)])}catch(x){}});</script>
        """
        v.loadHTMLString(html, baseURL: URL(string: Site.origin + "/"))
        return v
    }

    func updateUIView(_ v: WKWebView, context: Context) {}

    static func dismantleUIView(_ v: WKWebView, coordinator: Watch) {
        v.configuration.userContentController.removeScriptMessageHandler(forName: "app")
        v.loadHTMLString("", baseURL: nil)
    }

    final class Watch: NSObject, WKScriptMessageHandler, WKNavigationDelegate {
        let info: (Int, Int) -> Void
        init(_ info: @escaping (Int, Int) -> Void) { self.info = info }

        func userContentController(_ c: WKUserContentController, didReceive m: WKScriptMessage) {
            guard let a = m.body as? [NSNumber], a.count == 2 else { return }
            info(a[0].intValue, a[1].intValue)
        }

        /// روابطُ يوتيوب داخلَ الإطار تُفتح خارجَ التطبيق.
        func webView(_ v: WKWebView, decidePolicyFor a: WKNavigationAction, decisionHandler: @escaping (WKNavigationActionPolicy) -> Void) {
            guard a.targetFrame?.isMainFrame != false, a.navigationType == .linkActivated || a.targetFrame == nil, let u = a.request.url else {
                decisionHandler(.allow)
                return
            }
            decisionHandler(.cancel)
            if u.scheme == "https" { UIApplication.shared.open(u) }
        }
    }
}
