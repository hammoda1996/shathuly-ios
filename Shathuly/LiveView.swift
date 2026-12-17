import SwiftUI

/// الدرسُ المباشر أصليّاً — كـ`LiveScreen.kt`: أعلى الهواء هو؟ ومن يسمعه، و«استمع الآن»
/// (ويبقى يُسمع إن تنقّل في التطبيق أو أقفل الشاشة)، وجودةٌ خفيفةٌ للإنترنت الضعيف،
/// وملفُّ الدرس. وإدارةُ البثّ للمشرف (العنوانُ والاستوديو ورابطُ الضيوف) صفحةُ الموقع.
struct LiveView: View {
    @EnvironmentObject private var shell: Shell
    @EnvironmentObject private var repo: Repo
    @Environment(\.palette) private var p
    @ObservedObject private var audio = Audio.shared
    @AppStorage("live.low") private var low = false

    @State private var loaded = false
    @State private var error = ""
    @State private var configured = true
    @State private var live = false
    @State private var listeners = 0
    @State private var since = ""
    @State private var title = ""
    @State private var savedTitle = ""
    @State private var savedAuthor = ""
    @State private var savedCategory = ""
    @State private var studio = false
    @State private var pdfURL = ""
    @State private var pdfName = ""
    @State private var pdfLocal: URL?
    @State private var opening = false
    @State private var att: LiveAttendance?

    private var isAdmin: Bool { shell.isAdmin || repo.snap?.isAdmin == true }
    private var mine: Bool { audio.itemId == "live" }

    var body: some View {
        SubPage(title: "الدرس المباشر", refresh: { await load() }) {
            if !loaded {
                EmptyCard(text: error.isEmpty ? "جارٍ الجلب…" : error)
            } else if !configured {
                EmptyCard(text: "خدمةُ البثّ غيرُ مفعّلةٍ في هذه النسخة.")
            } else {
                /* كالموقع: للمشرف تعريفُ الدرس والاستوديو ورابطُ الضيوف فوق، وسجلُّ الحضور تحت */
                if isAdmin {
                    defineCard
                    if studio { studioCard }
                    GuestLinkCard()
                }
                status
                if isAdmin { attendCard }
            }
        }
        .task {
            await load()
            while !Task.isCancelled {
                try? await Task.sleep(nanoseconds: 15_000_000_000)
                await load()
            }
        }
        .sheet(item: Binding(get: { pdfLocal.map { Shown(url: $0) } }, set: { if $0 == nil { pdfLocal = nil } })) { s in
            NavigationStack {
                PDFReader(url: s.url, startPage: 1) { _, _ in }
                    .ignoresSafeArea(edges: .bottom)
                    .navigationTitle(pdfName.isEmpty ? "ملفّ الدرس" : pdfName)
                    .navigationBarTitleDisplayMode(.inline)
                    .toolbar {
                        ToolbarItem(placement: .cancellationAction) {
                            Button("إغلاق") { pdfLocal = nil }
                        }
                    }
            }
        }
    }

    // MARK: للمشرف

    private var defineCard: some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 3) {
                Text("تعريف الدرس").font(.app(size: 11, weight: .semibold)).foregroundColor(p.b400)
                Text(savedTitle.isEmpty ? "غير محدَّد — يُؤخذ من تطبيق البثّ" : savedTitle)
                    .font(.app(size: 14)).foregroundColor(savedTitle.isEmpty ? p.b400 : p.b800)
                    .lineLimit(1)
                Flow(spacing: 6, lineSpacing: 6) {
                    if !savedAuthor.isEmpty { Chip(text: savedAuthor) }
                    Chip(text: savedCategory.isEmpty ? "عام" : savedCategory)
                    if !pdfURL.isEmpty { Chip(text: "📕 مرفق") }
                }
                .padding(.top, 2)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            outlineButton("تغيير") { shell.goWeb("/live") }
        }
        .padding(16)
        .card()
    }

    private var studioCard: some View {
        Button { shell.goWeb("/studio") } label: {
            HStack(spacing: 12) {
                Text("🎙️").font(.app(size: 20))
                VStack(alignment: .leading, spacing: 2) {
                    Text("استوديو البثّ").font(.app(size: 14, weight: .bold)).foregroundColor(p.b800)
                    Text("متكلّمان في مكانين يسمع أحدُهما الآخر، وصوتُهما معاً للمستمعين")
                        .font(.app(size: 11)).foregroundColor(p.b500)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                Text("←").foregroundColor(p.b400)
            }
            .padding(16)
            .card()
        }
        .buttonStyle(Pressable())
    }

    private var attendCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text(live ? "من يحضر الآن" : "آخر درسٍ سُجّل")
                    .font(.display(size: 14, weight: .bold)).foregroundColor(p.b700)
                Spacer()
                outlineButton("عرض السجلّ") { shell.goWeb("/live/log") }
            }
            if let att, !(att.people.isEmpty && att.guests == 0) {
                Text(attSummary(att)).font(.app(size: 11)).foregroundColor(p.b500)
                VStack(spacing: 0) {
                    ForEach(Array(att.people.prefix(8).enumerated()), id: \.offset) { i, m in
                        if i > 0 { Divider() }
                        HStack(spacing: 12) {
                            ZStack(alignment: .bottomLeading) {
                                Avatar(url: m.avatar, size: 32)
                                if m.listening {
                                    Circle().fill(Color(hex: 0x10B981)).frame(width: 9, height: 9)
                                        .overlay(Circle().stroke(p.surface, lineWidth: 1.5))
                                }
                            }
                            VStack(alignment: .leading, spacing: 1) {
                                Text(m.name).font(.app(size: 13.5)).foregroundColor(p.b800).lineLimit(1)
                                Text("سمع \(Self.span(m.seconds))").font(.app(size: 11)).foregroundColor(p.b400)
                            }
                            .frame(maxWidth: .infinity, alignment: .leading)
                            if m.listening {
                                Text("يستمع الآن").font(.app(size: 10, weight: .semibold))
                                    .foregroundColor(Color(hex: 0xDC2626))
                                    .padding(.horizontal, 8).padding(.vertical, 3)
                                    .background(Capsule().fill(Color(hex: 0xFEF2F2)))
                            }
                        }
                        .padding(.vertical, 8)
                    }
                }
                if att.people.count > 8 {
                    Text("وغيرهم — افتح السجلّ لتراهم كلّهم.").font(.app(size: 11)).foregroundColor(p.b400)
                }
            } else {
                Text(live ? "لم يدخل أحدٌ بعد." : "لا حضورَ مسجَّل بعد — يُكتب الدرس في السجلّ من أوّل مستمع.")
                    .font(.app(size: 12)).foregroundColor(p.b500)
            }
        }
        .padding(18)
        .frame(maxWidth: .infinity, alignment: .leading)
        .card()
    }

    private func attSummary(_ a: LiveAttendance) -> String {
        var s = a.title.isEmpty ? "" : a.title + " · "
        s += "الحاضرون: \(a.people.count)"
        if a.guests > 0 { s += " · زوّارٌ بلا حساب: \(a.guests)" }
        if live { s += " · يستمع الآن: \(a.people.filter(\.listening).count + a.guestsNow)" }
        return s
    }

    /// «١٢ دقيقة» أو «ساعة و٥ دقائق» — كالموقع.
    static func span(_ sec: Int) -> String {
        let m = Int((Double(sec) / 60).rounded())
        if m < 1 { return "أقلّ من دقيقة" }
        if m < 60 { return "\(m) دقيقة" }
        let h = m / 60, r = m % 60
        return r > 0 ? "\(h) ساعة و\(r) دقيقة" : "\(h) ساعة"
    }

    private func outlineButton(_ label: String, _ tap: @escaping () -> Void) -> some View {
        Button(action: tap) {
            Text(label).font(.app(size: 11, weight: .bold)).foregroundColor(p.b700)
                .padding(.horizontal, 12).padding(.vertical, 6)
                .background(RoundedRectangle(cornerRadius: 10).fill(p.surface))
                .overlay(RoundedRectangle(cornerRadius: 10).stroke(p.b200, lineWidth: 1))
        }
        .buttonStyle(Pressable())
    }

    // MARK: حالُ البثّ

    private var elapsedText: String {
        guard let d = Clock.parse(since) else { return "" }
        let m = Int(Date().timeIntervalSince(d) / 60)
        if m < 0 { return "" }
        if m < 1 { return "بدأ الآن" }
        if m < 60 { return "منذ \(m) دقيقة" }
        return "منذ \(m / 60) ساعة و\(m % 60) دقيقة"
    }

    private var status: some View {
        VStack(spacing: 0) {
            HStack(spacing: 8) {
                Circle().fill(live ? Color(hex: 0xEF4444) : p.b300).frame(width: 8, height: 8)
                Text(live ? "على الهواء الآن" : "لا يوجد بثّ الآن")
                    .font(.app(size: 11, weight: .bold))
                    .foregroundColor(live ? Color(hex: 0xDC2626) : p.b500)
            }
            .padding(.horizontal, 12).padding(.vertical, 5)
            .background(Capsule().fill(live ? Color(hex: 0xFEF2F2) : p.b50))
            if live {
                Text(title.isEmpty ? "مجلسٌ مباشر" : title)
                    .font(.display(size: 18, weight: .bold)).foregroundColor(p.b800)
                    .multilineTextAlignment(.center)
                    .padding(.top, 16)
                let sub = [elapsedText, listeners > 0 ? "يسمعه \(listeners)" : ""].filter { !$0.isEmpty }.joined(separator: " · ")
                if !sub.isEmpty {
                    Text(sub).font(.app(size: 12)).foregroundColor(p.b500).padding(.top, 4)
                }
                Group {
                    if mine && (audio.playing || audio.failed.isEmpty) {
                        WideButton(label: audio.playing ? "إيقاف الاستماع" : "جارٍ الاتصال…", secondary: true) { audio.stop() }
                    } else {
                        WideButton(label: "استمع الآن") { listen() }
                    }
                }
                .padding(.top, 20)
                Button { low.toggle() } label: {
                    HStack(spacing: 8) {
                        Image(systemName: low ? "checkmark.square.fill" : "square")
                            .font(.app(size: 16)).foregroundColor(low ? p.primary : p.b300)
                        Text("جودةٌ خفيفة للإنترنت الضعيف — ثلثُ البيانات")
                            .font(.app(size: 12)).foregroundColor(p.b600)
                    }
                }
                .buttonStyle(.plain)
                .padding(.top, 12)
                .onChange(of: low) { _ in
                    if mine { audio.stop(); listen() }
                }
                if !pdfURL.isEmpty {
                    Button { Task { await openPDF() } } label: {
                        HStack(spacing: 8) {
                            if opening { ProgressView().controlSize(.small) } else { Text("📕") }
                            Text(pdfName.isEmpty ? "ملفّ الدرس" : pdfName)
                                .font(.app(size: 14, weight: .bold)).foregroundColor(p.b700).lineLimit(1)
                        }
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 11)
                        .background(RoundedRectangle(cornerRadius: 14).fill(p.surface))
                        .overlay(RoundedRectangle(cornerRadius: 14).stroke(p.b200, lineWidth: 1))
                    }
                    .buttonStyle(Pressable())
                    .disabled(opening)
                    .padding(.top, 12)
                }
                if !audio.failed.isEmpty && mine {
                    Text(audio.failed).font(.app(size: 12)).foregroundColor(Color(hex: 0xB91C1C))
                        .frame(maxWidth: .infinity)
                        .padding(.horizontal, 12).padding(.vertical, 8)
                        .background(RoundedRectangle(cornerRadius: 12).fill(Color(hex: 0xFEF2F2)))
                        .padding(.top, 12)
                }
                Text("الصوت يصل متأخّراً بضع ثوانٍ عن قول الشيخ — وهذا من طبيعة البثّ لا خللاً فيه.")
                    .font(.app(size: 11)).foregroundColor(p.b400)
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.top, 16)
            } else {
                Text("حين يبدأ الدرس يظهر هنا، ويصلك إشعارٌ على هاتفك إن كانت إشعارات المجالس مفعّلةً عندك.")
                    .font(.app(size: 14)).foregroundColor(p.b500)
                    .multilineTextAlignment(.center)
                    .lineSpacing(6)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.top, 16)
            }
        }
        .padding(24)
        .frame(maxWidth: .infinity)
        .card()
    }

    private func listen() {
        guard let url = URL(string: Site.origin + (low ? "/live-low.mp3" : "/live.mp3") + "?t=\(Int(Date().timeIntervalSince1970))") else { return }
        Task {
            let cookie = await Api.cookie()
            audio.open(id: "live", title: title.isEmpty ? "الدرس المباشر" : title, url: url, from: 0,
                       cookie: cookie, page: "/live", live: true)
            audio.toggle()
            _ = try? await Net.send("POST", "/api/live/attend")
        }
    }

    private func load() async {
        if Demo.on {
            loaded = true
            return
        }
        do {
            let o = try await Net.get("/api/live/status")
            configured = o.bool("configured", true)
            live = o.bool("live")
            listeners = o.int("listeners")
            title = o.str("title")
            since = o.str("since")
            savedTitle = o.str("saved_title")
            savedAuthor = o.str("saved_author")
            savedCategory = o.str("saved_category")
            studio = o.bool("studio")
            pdfURL = o.str("pdf_url")
            pdfName = o.str("pdf_name")
            loaded = true
            error = ""
            if isAdmin, let a = try? await Net.get("/api/live/listeners") { att = LiveAttendance.parse(a) }
            /* انتهى البثّ وما زال المشغّلُ عليه */
            if !live && mine { audio.stop() }
        } catch {
            if !loaded { self.error = Net.message(error) }
        }
    }

    private func openPDF() async {
        opening = true
        defer { opening = false }
        if let u = try? await LocalFiles.fetch("live-lesson", from: pdfURL, ext: "pdf") {
            pdfLocal = u
        }
    }
}

/// سجلُّ الحضور للمشرف (`/api/live/listeners`): من حضر، وكم سمع، وهل يستمع الآن.
struct LiveAttendance {
    struct Person {
        let name: String
        let avatar: String
        let seconds: Int
        let listening: Bool
    }
    let title: String
    let people: [Person]
    let guests: Int
    let guestsNow: Int

    static func parse(_ o: JSON) -> LiveAttendance {
        LiveAttendance(
            title: o.str("title"),
            people: o.arr("people").map {
                Person(name: $0.str("full_name"), avatar: $0.str("avatar_url"),
                       seconds: $0.int("seconds"), listening: $0.bool("listening"))
            },
            guests: o.int("guests"),
            guestsNow: o.int("guests_now")
        )
    }
}

/// «رابط الاستماع لغير الأعضاء» — كبطاقة الموقع (`/api/live/link`): يُنسخ ويُرسل، ويُجدَّد أو يوقف.
struct GuestLinkCard: View {
    @Environment(\.palette) private var p
    @State private var key: String?
    @State private var loaded = false
    @State private var busy = false
    @State private var copied = false
    @State private var err = ""
    @State private var asking: String?

    private var url: String { key.map { Site.origin + "/listen?k=" + $0 } ?? "" }

    var body: some View {
        /* حاويةٌ تبقى ولو خلت — فـ`Group` الخالي لا يُشغّل `.task` فلا يُجلب شيءٌ أبداً */
        VStack(spacing: 0) {
            if loaded {
                VStack(alignment: .leading, spacing: 10) {
                    HStack(alignment: .top, spacing: 12) {
                        Text("🔗").font(.app(size: 20))
                        VStack(alignment: .leading, spacing: 2) {
                            Text("رابط الاستماع لغير الأعضاء").font(.app(size: 14, weight: .bold)).foregroundColor(p.b800)
                            Text("من فتحه سمع الدرس المباشر بلا حساب — ولا يفتح له شيئاً غيرَه من الملتقى. ويُعدّ من سمع به في سجلّ الحضور بلا أسماء.")
                                .font(.app(size: 11)).foregroundColor(p.b500)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }
                    if key != nil {
                        Text(url)
                            .font(.app(size: 11)).foregroundColor(p.b700)
                            .textSelection(.enabled)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .environment(\.layoutDirection, .leftToRight)
                            .padding(.horizontal, 12).padding(.vertical, 8)
                            .background(RoundedRectangle(cornerRadius: 12).fill(p.b50.opacity(0.7)))
                        HStack(spacing: 8) {
                            Button {
                                UIPasteboard.general.string = url
                                copied = true
                                Task {
                                    try? await Task.sleep(nanoseconds: 2_500_000_000)
                                    copied = false
                                }
                            } label: {
                                Text(copied ? "نُسخ ✓" : "انسخ الرابط")
                                    .font(.app(size: 12, weight: .bold)).foregroundColor(.white)
                                    .frame(maxWidth: .infinity).padding(.vertical, 9)
                                    .background(RoundedRectangle(cornerRadius: 12).fill(p.primary))
                            }
                            .buttonStyle(Pressable())
                            if let u = URL(string: url) {
                                ShareLink(item: u, subject: Text("الدرس المباشر"), message: Text("استمع إلى الدرس المباشر في الملتقى:")) {
                                    Text("أرسل")
                                        .font(.app(size: 12, weight: .bold)).foregroundColor(p.b700)
                                        .frame(maxWidth: .infinity).padding(.vertical, 9)
                                        .background(RoundedRectangle(cornerRadius: 12).fill(p.surface))
                                        .overlay(RoundedRectangle(cornerRadius: 12).stroke(p.b200, lineWidth: 1))
                                }
                            }
                        }
                        HStack(spacing: 8) {
                            Button { asking = "renew" } label: {
                                Text("رابطٌ جديد").font(.app(size: 11, weight: .semibold)).foregroundColor(p.b600)
                                    .frame(maxWidth: .infinity).padding(.vertical, 8)
                            }
                            .buttonStyle(.plain)
                            Button { asking = "stop" } label: {
                                Text("أوقف الرابط").font(.app(size: 11, weight: .semibold)).foregroundColor(Color(hex: 0xDC2626))
                                    .frame(maxWidth: .infinity).padding(.vertical, 8)
                            }
                            .buttonStyle(.plain)
                        }
                        .disabled(busy)
                    } else {
                        Button { Task { await act("renew") } } label: {
                            Text(busy ? "جارٍ الإنشاء..." : "أنشئ الرابط")
                                .font(.app(size: 12, weight: .bold)).foregroundColor(p.b700)
                                .frame(maxWidth: .infinity).padding(.vertical, 9)
                                .background(RoundedRectangle(cornerRadius: 12).fill(p.surface))
                                .overlay(RoundedRectangle(cornerRadius: 12).stroke(p.b200, lineWidth: 1))
                        }
                        .buttonStyle(Pressable())
                        .disabled(busy)
                    }
                    if !err.isEmpty {
                        Text(err).font(.app(size: 12)).foregroundColor(Color(hex: 0xB91C1C))
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(.horizontal, 12).padding(.vertical, 8)
                            .background(RoundedRectangle(cornerRadius: 12).fill(Color(hex: 0xFEF2F2)))
                    }
                }
                .padding(16)
                .card()
                .confirmationDialog(
                    asking == "stop"
                        ? "إيقافُ الرابط: لا يسمع أحدٌ بلا حساب حتى تُنشئ رابطاً جديداً. أتابع؟"
                        : "رابطٌ جديد يُبطل القديم: من معه الرابطُ القديم لا يسمع حتى يصله الجديد. أتابع؟",
                    isPresented: Binding(get: { asking != nil }, set: { if !$0 { asking = nil } }),
                    titleVisibility: .visible
                ) {
                    Button(asking == "stop" ? "أوقف الرابط" : "رابطٌ جديد", role: asking == "stop" ? .destructive : nil) {
                        let a = asking ?? "renew"
                        Task { await act(a) }
                    }
                    Button("إلغاء", role: .cancel) {}
                }
            }
        }
        .task { await load() }
    }

    private func load() async {
        if Demo.on { return }
        if let o = try? await Net.get("/api/live/link") {
            key = (o["key"] as? String).flatMap { $0.isEmpty ? nil : $0 }
        }
        loaded = true
    }

    private func act(_ action: String) async {
        busy = true
        err = ""
        defer { busy = false }
        do {
            let o = try await Net.send("POST", "/api/live/link", ["action": action])
            key = (o["key"] as? String).flatMap { $0.isEmpty ? nil : $0 }
            copied = false
        } catch {
            err = Net.message(error)
        }
    }
}
