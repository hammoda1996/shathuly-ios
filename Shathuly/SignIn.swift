import AuthenticationServices
import UIKit
#if canImport(GoogleSignIn)
import GoogleSignIn
#endif

/// الدخولُ بحساب جوجل وبحساب آبل — يطلبه زرُّ صفحة الدخول في الموقع
/// (`ShathulyNative.google()` و`ShathulyNative.apple()`)، فجوجل يرفض الدخولَ من
/// متصفّحٍ مدمج. ورمزُ الهويّة يعود إلى الصفحة (`window.__oauthResult`) فتُرسله هي
/// إلى الخادم، فتُكتب الجلسةُ في كعكتها كأيّ دخول.
///
/// وآبل تشترط زرَّها في كلّ تطبيقٍ فيه دخولٌ بجوجل.
@MainActor
final class SignIn: NSObject {
    static let shared = SignIn()

    /// يُردّ إلى الصفحة: `{ provider, ok, credential, name, error }`.
    var reply: (([String: Any]) -> Void)?

    /// النافذةُ التي تُعرض عليها نافذةُ آبل — تُحفظ قبل الطلب.
    private var anchor: UIWindow?

    // MARK: جوجل

    /// معرّفُ التطبيق عند جوجل — في Info.plist (GIDClientID) من إعداد البناء.
    private var googleClientId: String {
        (Bundle.main.object(forInfoDictionaryKey: "GIDClientID") as? String)?.trimmingCharacters(in: .whitespaces) ?? ""
    }

    var googleReady: Bool {
        #if canImport(GoogleSignIn)
        return googleClientId.hasSuffix(".apps.googleusercontent.com")
        #else
        return false
        #endif
    }

    func google() {
        #if canImport(GoogleSignIn)
        guard googleReady, let top = Shell.topController() else {
            reply?(["provider": "google", "ok": false, "error": "unavailable"])
            return
        }
        GIDSignIn.sharedInstance.configuration = GIDConfiguration(clientID: googleClientId)
        GIDSignIn.sharedInstance.signIn(withPresenting: top) { [weak self] result, error in
            Task { @MainActor in
                if let token = result?.user.idToken?.tokenString {
                    self?.reply?(["provider": "google", "ok": true, "credential": token, "name": result?.user.profile?.name ?? ""])
                } else {
                    let cancelled = (error as NSError?)?.code == GIDSignInError.canceled.rawValue
                    self?.reply?(["provider": "google", "ok": false, "error": cancelled ? "cancel" : "failed"])
                }
            }
        }
        #else
        reply?(["provider": "google", "ok": false, "error": "unavailable"])
        #endif
    }

    static func handle(_ url: URL) -> Bool {
        #if canImport(GoogleSignIn)
        return GIDSignIn.sharedInstance.handle(url)
        #else
        return false
        #endif
    }

    // MARK: آبل

    func apple() {
        let request = ASAuthorizationAppleIDProvider().createRequest()
        request.requestedScopes = [.fullName, .email]
        let controller = ASAuthorizationController(authorizationRequests: [request])
        anchor = Shell.topController()?.view.window
        controller.delegate = self
        controller.presentationContextProvider = self
        controller.performRequests()
    }
}

extension SignIn: ASAuthorizationControllerDelegate, ASAuthorizationControllerPresentationContextProviding {
    func presentationAnchor(for controller: ASAuthorizationController) -> ASPresentationAnchor {
        anchor ?? UIWindow()
    }

    func authorizationController(controller: ASAuthorizationController, didCompleteWithAuthorization authorization: ASAuthorization) {
        let cred = authorization.credential as? ASAuthorizationAppleIDCredential
        let token = cred?.identityToken.flatMap { String(data: $0, encoding: .utf8) } ?? ""
        /* والاسمُ لا تعطيه آبل إلّا في أوّل دخول — فيُرسل مع الرمز */
        let name = [cred?.fullName?.givenName, cred?.fullName?.familyName]
            .compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: " ")
        Task { @MainActor in
            if token.isEmpty {
                SignIn.shared.reply?(["provider": "apple", "ok": false, "error": "failed"])
            } else {
                SignIn.shared.reply?(["provider": "apple", "ok": true, "credential": token, "name": name])
            }
        }
    }

    func authorizationController(controller: ASAuthorizationController, didCompleteWithError error: Error) {
        let cancelled = (error as? ASAuthorizationError)?.code == .canceled
        Task { @MainActor in
            SignIn.shared.reply?(["provider": "apple", "ok": false, "error": cancelled ? "cancel" : "failed"])
        }
    }
}
