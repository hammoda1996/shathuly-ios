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
    @State private var title = ""
    @State private var pdfURL = ""
    @State private var pdfName = ""
    @State private var pdfLocal: URL?
    @State private var opening = false

    private var isAdmin: Bool { shell.isAdmin || repo.snap?.isAdmin == true }
    private var mine: Bool { audio.itemId == "live" }

    var body: some View {
        SubPage(
            title: "الدرس المباشر",
            trailing: isAdmin ? AnyView(PillButton(label: "إدارة البثّ") { shell.goWeb("/live") }) : nil,
            refresh: { await load() }
        ) {
            if !loaded {
                EmptyCard(text: error.isEmpty ? "جارٍ الجلب…" : error)
            } else if !configured {
                EmptyCard(text: "خدمةُ البثّ غيرُ مفعّلةٍ في هذه النسخة.")
            } else {
                status
                if !pdfURL.isEmpty { pdfCard }
                Text("الصوت يصل متأخّراً بضع ثوانٍ عن قول الشيخ — وهذا من طبيعة البثّ لا خللاً فيه.")
                    .font(.system(size: 11.5)).foregroundColor(p.b400)
                    .multilineTextAlignment(.center)
                    .frame(maxWidth: .infinity)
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

    private var status: some View {
        VStack(spacing: 14) {
            HStack(spacing: 8) {
                Circle().fill(live ? Color(hex: 0xEF4444) : p.b300).frame(width: 10, height: 10)
                Text(live ? "على الهواء الآن" : "لا يوجد بثّ الآن")
                    .font(.system(size: 15, weight: .bold))
                    .foregroundColor(live ? Color(hex: 0xEF4444) : p.b500)
            }
            if live {
                Text(title.isEmpty ? "مجلسٌ مباشر" : title)
                    .font(.system(size: 19, weight: .bold)).foregroundColor(p.b800)
                    .multilineTextAlignment(.center)
                if listeners > 0 {
                    Text("يسمعه \(listeners)").font(.system(size: 12.5)).foregroundColor(p.b500)
                }
                if mine {
                    Button { audio.toggle() } label: {
                        Image(systemName: audio.playing ? "pause.circle.fill" : "play.circle.fill")
                            .font(.system(size: 64)).foregroundColor(p.primary)
                    }
                    if !audio.playing && audio.failed.isEmpty {
                        Text("جارٍ الاتصال بالبثّ…").font(.system(size: 12)).foregroundColor(p.b500)
                    }
                    FormNote(text: audio.failed)
                    WideButton(label: "إيقاف الاستماع", secondary: true) { audio.stop() }
                } else {
                    WideButton(label: "استمع الآن") { listen() }
                }
                Toggle(isOn: $low) {
                    Text("جودةٌ خفيفة للإنترنت الضعيف — ثلثُ البيانات")
                        .font(.system(size: 12.5)).foregroundColor(p.b700)
                }
                .tint(p.primary)
                .onChange(of: low) { _ in
                    if mine { audio.stop(); listen() }
                }
                Text("يبقى الدرسُ يُسمع إن تنقّلت في التطبيق أو أقفلت الشاشة.")
                    .font(.system(size: 11.5)).foregroundColor(p.b400)
                    .multilineTextAlignment(.center)
            } else {
                Text("حين يبدأ الدرس يظهر هنا، ويصلك إشعارٌ على هاتفك إن كانت إشعارات المجالس مفعّلةً عندك.")
                    .font(.system(size: 13)).foregroundColor(p.b600)
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(20)
        .frame(maxWidth: .infinity)
        .card()
    }

    private var pdfCard: some View {
        Button {
            Task { await openPDF() }
        } label: {
            HStack(spacing: 12) {
                Text("📄").font(.system(size: 22))
                VStack(alignment: .leading, spacing: 2) {
                    Text("ملفّ الدرس").font(.system(size: 14, weight: .bold)).foregroundColor(p.b800)
                    if !pdfName.isEmpty { Text(pdfName).font(.system(size: 12)).foregroundColor(p.b500).lineLimit(1) }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                if opening { ProgressView() } else {
                    Image(systemName: "chevron.left").font(.system(size: 12, weight: .semibold)).foregroundColor(p.b300)
                }
            }
            .padding(14)
            .card()
        }
        .buttonStyle(Pressable())
        .disabled(opening)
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
            pdfURL = o.str("pdf_url")
            pdfName = o.str("pdf_name")
            loaded = true
            error = ""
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
