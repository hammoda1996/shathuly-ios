import SwiftUI
import UIKit
import WebKit

/// صفحةُ الموقع داخل التطبيق، وما بينها وبين الشريط السفليّ الأصليّ.
///
/// وهي صفحةٌ واحدةٌ للتطبيق كلّه كما في نسخة أندرويد: فالانتقالُ بين الأبواب
/// بموجّه الموقع نفسِه (`__appNav`) لا بتحميل صفحةٍ جديدة، فيكون فوريّاً.
/// وبين الموقع والتطبيق جسرٌ باسم `ShathulyNative` — الأسماءُ نفسُها التي
/// يناديها الموقعُ في أندرويد (`lib/nativeBridge.ts`).
@MainActor
final class Shell: NSObject, ObservableObject {

    /// المسارُ المعروض الآن — به يُلوَّن البابُ ويُعرف أيُظهَر الشريط.
    @Published private(set) var path = ""
    /// في الجهاز جلسةٌ — فتُعرض الرئيسيّةُ والأورادُ أصليّتين.
    @Published private(set) var hasSession = false
    /// وسائطُ آخرِ مسارٍ فُتح (`?city=…`) — تقرؤها الشاشاتُ الأصليّة.
    @Published private(set) var query: [String: String] = [:]
    /// مسارٌ له شاشةٌ أصليّة طُلبت صفحتُه في الموقع (للإضافة والتعديل) — فتُعرض الصفحة.
    @Published private(set) var webOnly: String?
    /// صفحةٌ ملأت الشاشة (قارئ الكتب) — فيُخفى الشريط.
    @Published private(set) var immersive = false
    /// صفحةُ الاستماع: بلا الشريط الأعلى ولا المشغّل المصغّر (لها رأسُها ومشغّلُها).
    @Published var bare = false
    /// وضعُ الموقع الليليّ — ليوافقه لونُ الشريط.
    @Published private(set) var dark = false
    /// للمشرف بابُ «التحكم» الذهبيّ.
    @Published private(set) var isAdmin = false
    /// أوّلُ تحميلٍ لم ينتهِ بعد.
    @Published private(set) var firstLoad = true
    /// تعذّر الوصولُ إلى الموقع — فتُعرض شاشةُ «أعد المحاولة».
    @Published private(set) var offline = false

    let webView: WKWebView
    private let refresh = UIRefreshControl()
    private var urlObserver: NSKeyValueObservation?
    /// الجلسةُ التي عُرفت صفةُ صاحبها — فلا يُسأل الخادمُ في كلّ انتقال.
    private var roleCheckedFor: String?
    private var downloads: [ObjectIdentifier: URL] = [:]

    /// دخل الأخُ (جلسةٌ جديدة) أو خرج — لتُحدَّث الشاشاتُ الأصليّة أو تُمحى.
    var onSignedIn: (() -> Void)?
    var onSignedOut: (() -> Void)?

    override init() {
        let config = WKWebViewConfiguration()
        config.applicationNameForUserAgent = "Mobile/15E148 Safari/604.1 " + Site.userAgentTag
        config.allowsInlineMediaPlayback = true
        config.mediaTypesRequiringUserActionForPlayback = []
        config.websiteDataStore = .default()
        let content = WKUserContentController()
        content.addUserScript(
            WKUserScript(source: Shell.bridgeScript, injectionTime: .atDocumentStart, forMainFrameOnly: true)
        )
        config.userContentController = content

        webView = WKWebView(frame: .zero, configuration: config)
        super.init()

        content.add(self, name: "native")
        webView.navigationDelegate = self
        webView.uiDelegate = self
        webView.allowsBackForwardNavigationGestures = true
        webView.isOpaque = false
        webView.backgroundColor = UIColor(named: "LaunchBg")
        webView.scrollView.backgroundColor = UIColor(named: "LaunchBg")
        webView.scrollView.keyboardDismissMode = .interactive
        if #available(iOS 16.4, *) {
            webView.isInspectable = true
        }

        refresh.addTarget(self, action: #selector(pulled), for: .valueChanged)
        webView.scrollView.refreshControl = refresh

        urlObserver = webView.observe(\.url, options: [.new]) { [weak self] web, _ in
            let url = web.url
            Task { @MainActor in self?.urlChanged(url) }
        }

        /* من دخل قبلُ تُعرض له الرئيسيّةُ الأصليّةُ من الجهاز في الحال،
         * والصفحةُ تُحمَّل وراءها */
        if Demo.on {
            switch Demo.screen {
            case "home": path = "/dashboard"
            case "majalis": path = "/majalis"
            case "members": path = "/members"
            case "prayer": path = "/prayer"
            case "library": path = "/library"
            case "chat": path = "/chat"
            case "chat-rooms": path = "/chat"; query = ["tab": "rooms"]
            case "member": path = "/members/" + Demo.memberId
            case "notify": path = "/notifications"
            case "rules": path = "/rules"
            case "profile": path = "/profile"
            case "book": path = "/library/" + Demo.bookId
            case "quran": path = "/library"; query = ["quran": "1"]
            case "sura": path = "/library/" + Demo.suraId; query = ["from": "khatma"]
            case "sura-top": path = "/library/" + Demo.suraId; Keep.put("quran_script", "amiri")
            case "sura-hafs": path = "/library/" + Demo.suraId; Keep.put("quran_script", "hafs")
            case "sura-ayah": path = "/library/" + Demo.suraId; query = ["from": "quran", "ayah": "255"]
            case "audio", "reading": path = "/library/" + Demo.audioId
            case "thread": path = "/chat/" + Demo.threadId
            case "live": path = "/live"
            default: path = "/tasks"
            }
            hasSession = true
            firstLoad = false
            return
        }
        if UserDefaults.standard.double(forKey: "doc.bootstrap.at") > 0 {
            path = "/dashboard"
            hasSession = true
            firstLoad = false
        }

        webView.load(URLRequest(url: Site.start))
    }

    // MARK: - ما يُنادى من الواجهة

    /// ضغطةٌ على بابٍ في الشريط.
    func open(_ tab: Tab) {
        if tab.path == "/library" { libraryHome &+= 1 }
        go(tab.path)
    }

    /// لمسةٌ على «المكتبة» في الشريط — تُرجعها إلى رئيستها من أيّ صفحةٍ فيها (رفٍّ أو سلسلةٍ أو قرآن).
    @Published private(set) var libraryHome = 0

    /// ما قرأته شاشةٌ من `query` فلا تعود إليه إذا أُعيد رسمُها (كالرجوع من مادّةٍ إلى المكتبة).
    func clearQuery() { if !query.isEmpty { query = [:] } }

    /// فتحُ صفحةٍ من الموقع — بموجّهه إن كان جاهزاً، وإلّا بتحميلها.
    func go(_ target: String) { go(target, web: false) }

    private func go(_ target: String, web: Bool) {
        var bare = target
        if let q = bare.firstIndex(where: { $0 == "?" || $0 == "#" }) { bare = String(bare[..<q]) }
        if webOnly != nil && webOnly != bare { webOnly = nil }
        var q: [String: String] = [:]
        if let comps = URLComponents(string: Site.origin + target) {
            for item in comps.queryItems ?? [] { q[item.name] = item.value ?? "" }
            /* «#m-…» مجلسٌ بعينه — يُذهب إليه في صفحة مدينته */
            if let f = comps.fragment, f.hasPrefix("m-") { q["m"] = String(f.dropFirst(2)) }
        }
        query = q
        path = bare
        /* مادّةٌ لها شاشتُها الأصليّة: الصفحةُ وراءها بلا وسائط — فلا يُقدّم قارئُ الموقع «ختمتي» معها */
        let page = !web && Native.idAfter("/library/", in: bare) != nil ? bare : target
        let safe = page.replacingOccurrences(of: "\\", with: "").replacingOccurrences(of: "'", with: "")
        let js = "(function(){if(window.__appNav){window.__appNav('\(safe)');return true}return false})()"
        webView.evaluateJavaScript(js) { [weak self] result, _ in
            guard let self else { return }
            if (result as? Bool) != true {
                self.load(page)
            }
        }
    }

    /// صفحةُ الموقع لمسارٍ له شاشةٌ أصليّة — لإضافة المجالس وتعديلها مثلاً.
    func goWeb(_ target: String) {
        var bare = target
        if let q = bare.firstIndex(where: { $0 == "?" || $0 == "#" }) { bare = String(bare[..<q]) }
        go(target, web: true)
        webOnly = bare
    }

    /// مادّةٌ مكانَ مادّة (صيغةٌ أخرى، أو الحلقةُ التالية) — فالرجوعُ منها إلى حيث جاء لا إلى التي قبلها.
    func replace(_ target: String) {
        query["ayah"] = nil
        path = target
    }

    /// رجوعٌ من صفحةٍ فرعيّة — بتاريخ الموقع (فالانتقالُ إليها كان بموجّهه)،
    /// وإلّا فإلى الرئيسيّة.
    func back() {
        if !Demo.on && webView.canGoBack {
            webView.goBack()
        } else {
            go("/dashboard")
        }
    }

    /// الخروجُ من الحساب — من داخل صفحة الموقع لتُمحى كعكةُ الجلسة في خزانتها،
    /// ثمّ صفحةُ الدخول. ويُنسى رمزُ الجهاز قبله فلا تصله إشعاراتُ صاحب الحساب.
    func signOut() {
        Task {
            await Push.forget()
            let js = "fetch('/api/auth/logout',{method:'POST',headers:{'Content-Type':'application/json'},body:'{}',credentials:'same-origin'}).catch(function(){}).then(function(){location.href='/login'})"
            webView.evaluateJavaScript(js) { [weak self] _, error in
                if error != nil { self?.load("/login") }
            }
        }
    }

    /// زرُّ الوضع الليليّ في شريط الأعلى — كزرّ الموقع: يُحفظ في الموقع نفسِه (`theme`)
    /// فتتبعه صفحاتُه، وتتلوّن الشاشاتُ الأصليّةُ معه.
    func toggleDark() {
        dark.toggle()
        let next = dark ? "dark" : "light"
        Shelf.defaults.set(next, forKey: Shelf.themeKey)
        let js = "(function(){var d=\(dark ? "true" : "false");document.documentElement.classList.toggle('dark',d);try{localStorage.setItem('theme','\(next)')}catch(e){}})()"
        webView.evaluateJavaScript(js, completionHandler: nil)
    }

    /// بعد حذف الحساب — الجلسةُ مُحيت في الخادم، فتُفتح الصفحةُ الأولى.
    func afterDelete() {
        load("/")
    }

    /// صفحةٌ أصليّةٌ ملأت الشاشة (قارئُ الكتاب) — فيُخفى الشريط.
    func setImmersive(_ on: Bool) {
        immersive = on
    }

    func retry() {
        offline = false
        if webView.url == nil {
            webView.load(URLRequest(url: Site.start))
        } else {
            webView.reload()
        }
    }

    // MARK: - داخليّ

    private func load(_ path: String) {
        guard let url = URL(string: Site.origin + path) else { return }
        webView.load(URLRequest(url: url))
    }

    @objc private func pulled() {
        webView.reload()
    }

    private func urlChanged(_ url: URL?) {
        guard let url, Shell.isOurs(url) else { return }
        setPath(url.path.isEmpty ? "/" : url.path)
    }

    private func setPath(_ p: String) {
        if p != path { path = p }
        if let w = webOnly, w != p { webOnly = nil }
        if !Site.isAppPage(p) {
            immersive = false
            if p == "/login" || p == "/" {
                isAdmin = false
                roleCheckedFor = nil
                if hasSession {
                    hasSession = false
                    onSignedOut?()
                }
            }
        } else {
            Task { await checkRole() }
        }
    }

    /// أهو مشرفٌ؟ — من نداء الإقلاع الذي يقرؤه تطبيقُ أندرويد (`user.role`).
    private func checkRole() async {
        let cookies = await webView.configuration.websiteDataStore.httpCookieStore.allCookies()
        guard let session = cookies.first(where: { $0.name == Site.sessionCookie && $0.domain.hasSuffix(Site.host) }) else {
            return
        }
        if roleCheckedFor == session.value { return }
        roleCheckedFor = session.value
        /* جلسةٌ جديدةٌ بعد صفحة الدخول — أو أوّلُ فتحٍ لمن دخل */
        if !hasSession { hasSession = true }
        onSignedIn?()

        guard let url = URL(string: Site.origin + "/api/app/v1/bootstrap?days=1") else { return }
        var request = URLRequest(url: url)
        request.setValue("\(session.name)=\(session.value)", forHTTPHeaderField: "Cookie")
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        do {
            let (data, response) = try await URLSession.shared.data(for: request)
            guard (response as? HTTPURLResponse)?.statusCode == 200,
                  let json = try JSONSerialization.jsonObject(with: data) as? [String: Any],
                  let user = json["user"] as? [String: Any]
            else {
                roleCheckedFor = nil
                return
            }
            isAdmin = (user["role"] as? String) == "admin"
        } catch {
            roleCheckedFor = nil
        }
    }

    /// ردُّ الدخول بجوجل أو آبل إلى صفحة الدخول (`window.__oauthResult`).
    func oauthReply(_ result: [String: Any]) {
        guard let data = try? JSONSerialization.data(withJSONObject: result),
              let json = String(data: data, encoding: .utf8)
        else { return }
        webView.evaluateJavaScript("window.__oauthResult && window.__oauthResult(\(json))")
    }

    static func isOurs(_ url: URL) -> Bool {
        guard let host = url.host?.lowercased() else { return false }
        return host == Site.host || host.hasSuffix("." + Site.host)
    }

    /// أعلى شاشةٍ معروضة — منها تُعرض نوافذُ التنبيه والمشاركة.
    static func topController() -> UIViewController? {
        let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
        let window = scenes.flatMap(\.windows).first(where: \.isKeyWindow) ?? scenes.first?.windows.first
        var top = window?.rootViewController
        while let next = top?.presentedViewController { top = next }
        return top
    }

    /// الجسرُ — بالأسماء التي يناديها الموقع (`ShathulyNative`).
    private static let bridgeScript = """
    (function () {
      function post(fn, arg) {
        try { window.webkit.messageHandlers.native.postMessage({ fn: fn, arg: arg }); } catch (e) {}
      }
      window.ShathulyNative = {
        route: function (p) { post('route', String(p || '')); },
        immersive: function (on) { post('immersive', !!on); },
        grab: function (on) {},
        theme: function (t) { post('theme', String(t || '')); },
        themeChoice: function (t) { post('themeChoice', String(t || '')); },
        google: function () { post('google', ''); },
        apple: function () { post('apple', ''); }
      };
    })();
    """
}

// MARK: - الجسر

extension Shell: WKScriptMessageHandler {
    func userContentController(_ controller: WKUserContentController, didReceive message: WKScriptMessage) {
        guard let body = message.body as? [String: Any], let fn = body["fn"] as? String else { return }
        switch fn {
        case "route":
            guard var p = body["arg"] as? String, p.hasPrefix("/"), p.count <= 200 else { return }
            if let q = p.firstIndex(where: { $0 == "?" || $0 == "#" }) { p = String(p[..<q]) }
            setPath(p)
        case "immersive":
            immersive = (body["arg"] as? Bool) ?? false
        case "google", "apple":
            /* الدخولُ بجوجل أو آبل من صفحة الدخول — والرمزُ يعود إليها */
            SignIn.shared.reply = { [weak self] result in self?.oauthReply(result) }
            if fn == "google" { SignIn.shared.google() } else { SignIn.shared.apple() }
        case "theme":
            dark = (body["arg"] as? String) == "dark"
        case "themeChoice":
            Shelf.defaults.set(body["arg"] as? String ?? "", forKey: Shelf.themeKey)
        default:
            break
        }
    }
}

// MARK: - التنقّل

extension Shell: WKNavigationDelegate {

    func webView(
        _ webView: WKWebView,
        decidePolicyFor action: WKNavigationAction,
        decisionHandler: @escaping (WKNavigationActionPolicy) -> Void
    ) {
        guard let url = action.request.url else {
            decisionHandler(.cancel)
            return
        }
        let scheme = url.scheme?.lowercased() ?? ""

        if scheme == "about" || scheme == "blob" || scheme == "data" {
            decisionHandler(.allow)
            return
        }
        guard scheme == "http" || scheme == "https" else {
            /* هاتفٌ وبريدٌ وواتساب… — تُفتح في تطبيقاتها */
            UIApplication.shared.open(url)
            decisionHandler(.cancel)
            return
        }
        if action.shouldPerformDownload {
            decisionHandler(.download)
            return
        }
        /* الإطاراتُ داخل الصفحة (مقاطعُ يوتيوب مثلاً) تُترك */
        if let frame = action.targetFrame, !frame.isMainFrame {
            decisionHandler(.allow)
            return
        }
        if Shell.isOurs(url) {
            if action.targetFrame == nil {
                /* رابطٌ لنافذةٍ جديدة من الموقع نفسه — يُفتح في مكانه */
                webView.load(action.request)
                decisionHandler(.cancel)
                return
            }
            decisionHandler(.allow)
            return
        }
        /* موقعٌ آخر — في سفاري، ويبقى التطبيقُ على صفحته */
        UIApplication.shared.open(url)
        decisionHandler(.cancel)
    }

    func webView(
        _ webView: WKWebView,
        decidePolicyFor response: WKNavigationResponse,
        decisionHandler: @escaping (WKNavigationResponsePolicy) -> Void
    ) {
        if !response.canShowMIMEType {
            decisionHandler(.download)
        } else {
            decisionHandler(.allow)
        }
    }

    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        firstLoad = false
        offline = false
        refresh.endRefreshing()
    }

    func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) {
        failed(error)
    }

    func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) {
        failed(error)
    }

    private func failed(_ error: Error) {
        refresh.endRefreshing()
        let e = error as NSError
        /* إلغاءٌ منّا أو تحويلٌ إلى تنزيل — ليس انقطاعاً */
        if e.domain == NSURLErrorDomain && e.code == NSURLErrorCancelled { return }
        if e.domain == "WebKitErrorDomain" && (e.code == 102 || e.code == 204) { return }
        if e.domain == NSURLErrorDomain {
            firstLoad = false
            offline = true
        }
    }

    func webViewWebContentProcessDidTerminate(_ webView: WKWebView) {
        webView.reload()
    }

    func webView(_ webView: WKWebView, navigationAction: WKNavigationAction, didBecome download: WKDownload) {
        download.delegate = self
    }

    func webView(_ webView: WKWebView, navigationResponse: WKNavigationResponse, didBecome download: WKDownload) {
        download.delegate = self
    }
}

// MARK: - التنزيل: يُحفظ الملفُّ ثمّ تُعرض نافذةُ المشاركة (ومنها «حفظ الصورة»)

extension Shell: WKDownloadDelegate {

    func download(
        _ download: WKDownload,
        decideDestinationUsing response: URLResponse,
        suggestedFilename: String,
        completionHandler: @escaping (URL?) -> Void
    ) {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let name = suggestedFilename.isEmpty ? "shathuly" : suggestedFilename
        let url = dir.appendingPathComponent(name)
        downloads[ObjectIdentifier(download)] = url
        completionHandler(url)
    }

    func downloadDidFinish(_ download: WKDownload) {
        guard let url = downloads.removeValue(forKey: ObjectIdentifier(download)),
              let top = Shell.topController()
        else { return }
        let share = UIActivityViewController(activityItems: [url], applicationActivities: nil)
        share.popoverPresentationController?.sourceView = top.view
        share.popoverPresentationController?.sourceRect = CGRect(
            x: top.view.bounds.midX, y: top.view.bounds.midY, width: 0, height: 0
        )
        top.present(share, animated: true)
    }

    func download(_ download: WKDownload, didFailWithError error: Error, resumeData: Data?) {
        downloads.removeValue(forKey: ObjectIdentifier(download))
    }
}

// MARK: - نوافذُ الموقع: التنبيهُ والتأكيدُ والسؤال، والنوافذُ الجديدة، والميكروفون

extension Shell: WKUIDelegate {

    func webView(
        _ webView: WKWebView,
        createWebViewWith configuration: WKWebViewConfiguration,
        for action: WKNavigationAction,
        windowFeatures: WKWindowFeatures
    ) -> WKWebView? {
        if let url = action.request.url {
            if Shell.isOurs(url) {
                webView.load(action.request)
            } else {
                UIApplication.shared.open(url)
            }
        }
        return nil
    }

    func webView(
        _ webView: WKWebView,
        runJavaScriptAlertPanelWithMessage message: String,
        initiatedByFrame frame: WKFrameInfo,
        completionHandler: @escaping () -> Void
    ) {
        guard let top = Shell.topController() else {
            completionHandler()
            return
        }
        let alert = UIAlertController(title: nil, message: message, preferredStyle: .alert)
        alert.addAction(UIAlertAction(title: "حسناً", style: .default) { _ in completionHandler() })
        top.present(alert, animated: true)
    }

    func webView(
        _ webView: WKWebView,
        runJavaScriptConfirmPanelWithMessage message: String,
        initiatedByFrame frame: WKFrameInfo,
        completionHandler: @escaping (Bool) -> Void
    ) {
        guard let top = Shell.topController() else {
            completionHandler(false)
            return
        }
        let alert = UIAlertController(title: nil, message: message, preferredStyle: .alert)
        alert.addAction(UIAlertAction(title: "إلغاء", style: .cancel) { _ in completionHandler(false) })
        alert.addAction(UIAlertAction(title: "نعم", style: .default) { _ in completionHandler(true) })
        top.present(alert, animated: true)
    }

    func webView(
        _ webView: WKWebView,
        runJavaScriptTextInputPanelWithPrompt prompt: String,
        defaultText: String?,
        initiatedByFrame frame: WKFrameInfo,
        completionHandler: @escaping (String?) -> Void
    ) {
        guard let top = Shell.topController() else {
            completionHandler(nil)
            return
        }
        let alert = UIAlertController(title: nil, message: prompt, preferredStyle: .alert)
        alert.addTextField { $0.text = defaultText }
        alert.addAction(UIAlertAction(title: "إلغاء", style: .cancel) { _ in completionHandler(nil) })
        alert.addAction(UIAlertAction(title: "موافق", style: .default) { _ in
            completionHandler(alert.textFields?.first?.text)
        })
        top.present(alert, animated: true)
    }

    /// الميكروفونُ والكاميرا لصفحات الموقع (الرسائلُ الصوتيّة والاستوديو) —
    /// يُعطى بلا سؤالٍ ثانٍ، فإذنُ النظام يُسأل مرّةً واحدة.
    func webView(
        _ webView: WKWebView,
        requestMediaCapturePermissionFor origin: WKSecurityOrigin,
        initiatedByFrame frame: WKFrameInfo,
        type: WKMediaCaptureType,
        decisionHandler: @escaping (WKPermissionDecision) -> Void
    ) {
        let host = origin.host.lowercased()
        decisionHandler(host == Site.host || host.hasSuffix("." + Site.host) ? .grant : .prompt)
    }
}
