import SwiftUI
import UIKit
import WebKit

@main
struct ShathulyApp: App {
    @UIApplicationDelegateAdaptor(AppDelegate.self) private var delegate
    @StateObject private var shell = Shell()
    @StateObject private var repo = Repo()
    @StateObject private var tasbih = Tasbih()
    @Environment(\.scenePhase) private var phase

    var body: some Scene {
        WindowGroup {
            RootView()
                .environmentObject(shell)
                .environmentObject(repo)
                .environmentObject(tasbih)
                .environment(\.layoutDirection, .rightToLeft)
                .font(.app(size: 16))
                .onOpenURL { url in _ = SignIn.handle(url) }
                .onAppear {
                    tasbih.attach(repo)
                    if Demo.on && Demo.screen == "tasbih" { tasbih.show() }
                    shell.onSignedIn = { [weak repo] in
                        repo?.signedIn()
                        Task { await Push.register() }
                    }
                    shell.onSignedOut = { [weak repo] in
                        Task {
                            await Push.forget()
                            await Prayers.clear()
                        }
                        repo?.clear()
                    }
                    /* لمسةُ إشعارٍ تفتح مسارَه */
                    AppDelegate.open = { [weak shell] path in shell?.go(path) }
                    if let path = AppDelegate.pending {
                        AppDelegate.pending = nil
                        shell.go(path)
                    }
                }
        }
        .onChange(of: phase) { now in
            /* عند العودة إلى التطبيق: يُحدَّث ما فيه ويُرسل ما بقي */
            if now == .active && shell.hasSession {
                Task { await repo.refreshAll() }
            }
        }
    }
}

/// الشاشاتُ الأصليّة — وما سواها صفحاتُ الموقع.
enum Native: Equatable {
    case home, awrad, majalis, members, prayer, library, chat
    /// الصفحاتُ الفرعيّة (المرحلة السادسة): صفحةُ العضو والتنبيهاتُ والبحثُ والخلوةُ والقوانين.
    case member(String), notify, search, khalwa, rules
    /// «حسابي» (المرحلة السابعة).
    case profile
    /// صفحةُ المادّة في المكتبة (المرحلة الثامنة).
    case book(String)
    /// داخلُ المحادثة (المرحلة التاسعة).
    case thread(String)
    /// الدرسُ المباشر (المرحلة العاشرة).
    case live

    static func of(_ path: String) -> Native? {
        switch path {
        case "/dashboard": return .home
        case "/tasks": return .awrad
        case "/majalis": return .majalis
        case "/members": return .members
        case "/prayer": return .prayer
        case "/library": return .library
        case "/chat": return .chat
        case "/notifications": return .notify
        case "/search": return .search
        case "/khalwa": return .khalwa
        case "/rules": return .rules
        case "/profile": return .profile
        case "/live": return .live
        default:
            if let id = idAfter("/members/", in: path) { return .member(id) }
            if let id = idAfter("/library/", in: path) { return .book(id) }
            if let id = idAfter("/chat/", in: path) { return .thread(id) }
            return nil
        }
    }

    /// معرّفٌ بعد بادئة — `/members/<uuid>` — وإلّا فلا.
    static func idAfter(_ prefix: String, in path: String) -> String? {
        guard path.hasPrefix(prefix) else { return nil }
        var rest = String(path.dropFirst(prefix.count))
        if rest.hasSuffix("/") { rest.removeLast() }
        let ok = rest.count == 36 && rest.allSatisfy { $0.isHexDigit || $0 == "-" }
        return ok ? rest : nil
    }
}

/// الشاشةُ كلُّها: صفحةُ الموقع، وتحتها الشريطُ السفليّ الأصليّ.
struct RootView: View {
    @EnvironmentObject private var shell: Shell
    @EnvironmentObject private var repo: Repo
    @ObservedObject private var audio = Audio.shared
    /// لوحةُ المفاتيح ظاهرة — فيُخفى الشريطُ السفليّ تحت الشاشات الأصليّة.
    @State private var keyboard = false

    /// الشاشةُ الأصليّةُ المعروضة — لمن في جهازه جلسة.
    private var native: Native? {
        guard shell.hasSession, shell.webOnly != shell.path else { return nil }
        return Native.of(shell.path)
    }

    private var tabs: [Tab] {
        shell.isAdmin || repo.snap?.isAdmin == true ? Site.tabs + [Site.adminTab] : Site.tabs
    }

    /// الشريطُ في صفحات التطبيق وحدها — لا في الدخول ولا داخل محادثةٍ
    /// ولا في قارئٍ ملأ الشاشة.
    private var showBar: Bool {
        Site.isAppPage(shell.path) && !Site.isChatThread(shell.path) && !shell.immersive
            && !(keyboard && native != nil)
    }

    var body: some View {
        ZStack {
            Color("LaunchBg").ignoresSafeArea()

            VStack(spacing: 0) {
                /* رأسُ الموقع فوق الشاشات الأصليّة (والمحادثةُ كذلك كالموقع) — وصفحاتُ الموقع لها
                   رأسُها؛ ويُطوى مع لوحة المفاتيح لتتّسع الكتابة */
                if native != nil && Site.isAppPage(shell.path) && !shell.immersive && !keyboard {
                    TopBar()
                        .environment(\.palette, Palette(dark: shell.dark))
                }
                ZStack {
                    WebContainer(webView: shell.webView)
                    switch native {
                    case .home:
                        HomeView()
                    case .awrad:
                        AwradView()
                    case .majalis:
                        MajalisView()
                    case .members:
                        MembersView()
                    case .prayer:
                        PrayerView()
                    case .library:
                        LibraryView()
                    case .chat:
                        ChatListView()
                    case .member(let id):
                        MemberView(memberId: id)
                    case .notify:
                        NotifyView()
                    case .search:
                        SearchView()
                    case .khalwa:
                        KhalwaView()
                    case .rules:
                        RulesView()
                    case .profile:
                        ProfileView()
                    case .book(let id):
                        BookView(itemId: id)
                    case .thread(let id):
                        ChatView(conversationId: id)
                            .id(id)
                    case .live:
                        LiveView()
                    case nil:
                        EmptyView()
                    }
                }
                .environment(\.palette, Palette(dark: shell.dark))
                /* تسجيلٌ يُسمع وصفحتُه غيرُ ظاهرة */
                if audio.active && showBar && shell.path != audio.page {
                    NowPlayingBar()
                        .environment(\.palette, Palette(dark: shell.dark))
                }
                if showBar {
                    TabBar(
                        tabs: tabs,
                        selected: Site.tabIndex(for: shell.path, tabs: tabs),
                        dark: shell.dark,
                        onTap: { shell.open($0) }
                    )
                    .transition(.move(edge: .bottom))
                }
            }
            /* صفحةُ الموقع تتدبّر لوحةَ المفاتيح بنفسها، والشاشاتُ الأصليّةُ ترتفع فوقها */
            .ignoresSafeArea(native == nil ? .keyboard : [])
            .animation(.easeOut(duration: 0.18), value: showBar)

            if shell.firstLoad && native == nil {
                Splash()
            }
            if shell.offline && native == nil {
                Offline(retry: { shell.retry() })
            }
        }
        .onChange(of: native) { now in
            /* رجع من صفحةٍ في الموقع — فلعلّه غيّر فيها ما يظهر هنا (كتنبيه الصلاة) */
            if now != nil { Task { await repo.refreshIfStale() } }
        }
        .onChange(of: repo.signedOut) { out in
            /* أخرجه الخادمُ من حسابه — فصفحةُ الموقع تأخذه إلى الدخول */
            if out && shell.hasSession { shell.retry() }
        }
        .onReceive(NotificationCenter.default.publisher(for: UIResponder.keyboardWillShowNotification)) { _ in
            keyboard = true
        }
        .onReceive(NotificationCenter.default.publisher(for: UIResponder.keyboardWillHideNotification)) { _ in
            keyboard = false
        }
        .preferredColorScheme(shell.dark ? .dark : .light)
    }
}

struct WebContainer: UIViewRepresentable {
    let webView: WKWebView

    func makeUIView(context: Context) -> WKWebView { webView }
    func updateUIView(_ uiView: WKWebView, context: Context) {}
}

/// الشريطُ السفليّ — على صورة شريط الموقع: أيقونةٌ فوق اسم، و«التحكم» ذهبيّ.
struct TabBar: View {
    let tabs: [Tab]
    let selected: Int?
    let dark: Bool
    let onTap: (Tab) -> Void

    private let brand = Color(red: 0x2D / 255, green: 0x66 / 255, blue: 0x4C / 255)
    private let brandDark = Color(red: 0x7F / 255, green: 0xC4 / 255, blue: 0xA0 / 255)
    private let gold = Color(red: 0xB4 / 255, green: 0x8A / 255, blue: 0x2C / 255)
    private let muted = Color(red: 0x7F / 255, green: 0x9C / 255, blue: 0x8D / 255)

    var body: some View {
        HStack(spacing: 0) {
            ForEach(Array(tabs.enumerated()), id: \.offset) { index, tab in
                let on = index == selected
                Button {
                    onTap(tab)
                } label: {
                    VStack(spacing: 3) {
                        Image(systemName: tab.icon)
                            .font(.app(size: 19, weight: on ? .semibold : .regular))
                            .frame(height: 22)
                        Text(tab.label)
                            .font(.app(size: 10, weight: on ? .bold : .medium))
                            .lineLimit(1)
                            .minimumScaleFactor(0.75)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 7)
                    .contentShape(Rectangle())
                    .foregroundColor(color(on: on, gold: tab.gold))
                }
                .buttonStyle(.plain)
                .accessibilityLabel(tab.label)
                .accessibilityAddTraits(on ? .isSelected : [])
            }
        }
        .padding(.horizontal, 4)
        .background(
            (dark ? Color(red: 0.07, green: 0.10, blue: 0.09) : Color.white)
                .ignoresSafeArea(edges: .bottom)
        )
        .overlay(alignment: .top) {
            Rectangle()
                .fill(dark ? Color.white.opacity(0.08) : Color.black.opacity(0.08))
                .frame(height: 0.5)
        }
    }

    private func color(on: Bool, gold isGold: Bool) -> Color {
        if isGold { return gold }
        if on { return dark ? brandDark : brand }
        return muted
    }
}

/// ما يُعرض حتّى تصل أوّلُ صفحة.
struct Splash: View {
    var body: some View {
        ZStack {
            Color("LaunchBg").ignoresSafeArea()
            VStack(spacing: 18) {
                Image("Logo")
                    .resizable()
                    .scaledToFit()
                    .frame(width: 170, height: 170)
                ProgressView()
            }
        }
    }
}

/// تعذّر الوصولُ إلى الموقع.
struct Offline: View {
    let retry: () -> Void

    var body: some View {
        ZStack {
            Color("LaunchBg").ignoresSafeArea()
            VStack(spacing: 14) {
                Image(systemName: "wifi.slash")
                    .font(.app(size: 42))
                    .foregroundColor(.secondary)
                Text("تعذّر الاتّصال")
                    .font(.display(size: 20, weight: .bold))
                Text("تحقّق من الإنترنت ثمّ أعد المحاولة.")
                    .font(.app(size: 15))
                    .foregroundColor(.secondary)
                Button("أعد المحاولة", action: retry)
                    .buttonStyle(.borderedProminent)
                    .padding(.top, 6)
            }
            .padding(32)
        }
    }
}
