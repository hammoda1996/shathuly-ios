import Foundation

/// عنوانُ الموقع وأبوابُه — كما في نسخة أندرويد (`Site.kt`).
enum Site {
    static let host = "shathuly.com"
    static let origin = "https://shathuly.com"
    static let name = "شاذلي حلب"

    /// الصفحةُ الأولى بعد الدخول — والموقعُ يحوّل من لم يدخل إلى صفحة الدخول.
    static let start = URL(string: origin + "/dashboard")!

    /// اسمُ كعكة الجلسة في الموقع (`lib/auth.ts`).
    static let sessionCookie = "multaqa_session"

    /// علامةُ التطبيق في هويّة المتصفّح — بها يُخفي الموقعُ شريطَه السفليّ
    /// ويعرف أنّه داخل التطبيق (`lib/appClient.ts`). والرقمُ ٢ هو رقمُ
    /// «الشريطُ السفليّ أصليّ» في الموقع.
    static let userAgentTag = "ShathulyApp/2"

    /// أبوابُ الشريط السفليّ بترتيب الموقع.
    static let tabs: [Tab] = [
        Tab(path: "/dashboard", label: "الرئيسية", icon: "house"),
        Tab(path: "/tasks", label: "الأوراد", icon: "checklist"),
        Tab(path: "/majalis", label: "المجالس", icon: "person.3"),
        Tab(path: "/library", label: "المكتبة", icon: "books.vertical"),
        Tab(path: "/chat", label: "المحادثات", icon: "bubble.left.and.bubble.right"),
        Tab(path: "/members", label: "الأعضاء", icon: "person.2"),
    ]

    static let adminTab = Tab(path: "/admin", label: "التحكم", icon: "slider.horizontal.3", gold: true)

    /// صفحاتُ التطبيق التي يظهر معها الشريطُ السفليّ — وما عداها (الدخول
    /// والتسجيل والقوانين…) يُعرض وحدَه بلا شريط.
    static let appPaths = [
        "/dashboard", "/tasks", "/majalis", "/library", "/chat", "/members",
        "/admin", "/commitment", "/itikaf", "/khalwa", "/live", "/notifications",
        "/prayer", "/profile", "/search",
    ]

    static func isAppPage(_ path: String) -> Bool {
        appPaths.contains { path == $0 || path.hasPrefix($0 + "/") }
    }

    /// أهو داخل محادثةٍ؟ — فيُخفى الشريطُ ليكون مربّعُ الكتابة في أسفل الشاشة،
    /// كما يفعل الموقع.
    static func isChatThread(_ path: String) -> Bool {
        path.hasPrefix("/chat/") && path.count > "/chat/".count
    }

    /// البابُ الذي يتبعه هذا المسار — ليُلوَّن في الشريط.
    static func tabIndex(for path: String, tabs: [Tab]) -> Int? {
        tabs.firstIndex { path == $0.path || path.hasPrefix($0.path + "/") }
    }
}

struct Tab: Equatable {
    let path: String
    let label: String
    let icon: String
    var gold: Bool = false
}
