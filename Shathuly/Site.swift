import Foundation
import SwiftUI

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
        Tab(path: "/dashboard", label: "الرئيسية", icon: .home),
        Tab(path: "/tasks", label: "الأوراد", icon: .tasks),
        Tab(path: "/majalis", label: "المجالس", icon: .majalis),
        Tab(path: "/library", label: "المكتبة", icon: .library),
        Tab(path: "/chat", label: "المحادثات", icon: .chat),
        Tab(path: "/members", label: "الأعضاء", icon: .users),
    ]

    /// «التحكم» بدرع الموقع وذهبه — للمشرفين ولمن يقبل طلبات الانتساب (`canJoins`).
    static let adminTab = Tab(path: "/admin", label: "التحكم", icon: .shield, gold: true)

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
    let icon: SiteIcon.Kind
    var gold: Bool = false
}

/// أيقوناتُ الموقع نفسُها (`components/Icons.tsx`) — خطوطٌ بسُمك ١٫٨ على شبكة ٢٤×٢٤،
/// نُقلت مساراتُها كما هي (والأقواسُ منحنياتٍ مكافئة). فالشريطُ السفليُّ يطابق شريطَ الموقع.
struct SiteIcon: Shape {
    enum Kind: Equatable { case home, tasks, majalis, library, chat, users, shield }
    let kind: Kind

    func path(in rect: CGRect) -> Path {
        var p = Path()
        let s = min(rect.width, rect.height) / 24
        let ox = rect.midX - 12 * s, oy = rect.midY - 12 * s
        func pt(_ x: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x: ox + x * s, y: oy + y * s) }
        func box(_ x: CGFloat, _ y: CGFloat, _ w: CGFloat, _ h: CGFloat) -> CGRect {
            CGRect(x: ox + x * s, y: oy + y * s, width: w * s, height: h * s)
        }
        switch kind {
        case .home:
            p.move(to: pt(3, 10.5))
            p.addLine(to: pt(12, 3))
            p.addLine(to: pt(21, 10.5))
            p.move(to: pt(5, 9.8))
            p.addLine(to: pt(5, 20))
            p.addCurve(to: pt(6, 21), control1: pt(5, 20.552), control2: pt(5.448, 21))
            p.addLine(to: pt(18, 21))
            p.addCurve(to: pt(19, 20), control1: pt(18.552, 21), control2: pt(19, 20.552))
            p.addLine(to: pt(19, 9.8))
        case .tasks:
            p.addRoundedRect(in: box(3.5, 4, 17, 17), cornerSize: CGSize(width: 3 * s, height: 3 * s))
            p.move(to: pt(8, 12))
            p.addLine(to: pt(10.5, 14.5))
            p.addLine(to: pt(16, 9))
        case .majalis:
            p.move(to: pt(12, 6.5))
            p.addCurve(to: pt(6, 4.7), control1: pt(10.5, 5.2), control2: pt(8.6, 4.7))
            p.addCurve(to: pt(4.5, 6.1), control1: pt(5.1, 4.7), control2: pt(4.5, 5.3))
            p.addLine(to: pt(4.5, 16.5))
            p.addCurve(to: pt(6, 17.8), control1: pt(4.5, 17.3), control2: pt(5.1, 17.8))
            p.addCurve(to: pt(12, 19.6), control1: pt(8.6, 17.8), control2: pt(10.5, 18.3))
            p.addCurve(to: pt(18, 17.8), control1: pt(13.5, 18.3), control2: pt(15.4, 17.8))
            p.addCurve(to: pt(19.5, 16.5), control1: pt(18.9, 17.8), control2: pt(19.5, 17.3))
            p.addLine(to: pt(19.5, 6.1))
            p.addCurve(to: pt(18, 4.7), control1: pt(19.5, 5.3), control2: pt(18.9, 4.7))
            p.addCurve(to: pt(12, 6.5), control1: pt(15.4, 4.7), control2: pt(13.5, 5.2))
            p.closeSubpath()
            p.move(to: pt(12, 6.5))
            p.addLine(to: pt(12, 19))
        case .library:
            p.move(to: pt(4, 5.5))
            p.addCurve(to: pt(5.5, 4), control1: pt(4, 4.672), control2: pt(4.672, 4))
            p.addLine(to: pt(8, 4))
            p.addLine(to: pt(8, 20))
            p.addLine(to: pt(5.5, 20))
            p.addCurve(to: pt(4, 18.5), control1: pt(4.672, 20), control2: pt(4, 19.328))
            p.addLine(to: pt(4, 5.5))
            p.closeSubpath()
            p.move(to: pt(9.5, 4))
            p.addLine(to: pt(12, 4))
            p.addLine(to: pt(12, 20))
            p.addLine(to: pt(9.5, 20))
            p.addLine(to: pt(9.5, 4))
            p.closeSubpath()
            p.move(to: pt(14.4, 5.3))
            p.addLine(to: pt(16.8, 4.7))
            p.addCurve(to: pt(18.6, 5.8), control1: pt(17.6, 4.512), control2: pt(18.403, 5.002))
            p.addLine(to: pt(21.4, 17.4))
            p.addCurve(to: pt(20.3, 19.2), control1: pt(21.588, 18.2), control2: pt(21.098, 19.003))
            p.addLine(to: pt(17.9, 19.8))
            p.addLine(to: pt(14.4, 5.3))
            p.closeSubpath()
        case .chat:
            p.move(to: pt(21, 12))
            p.addCurve(to: pt(13, 20), control1: pt(21, 16.418), control2: pt(17.418, 20))
            p.addLine(to: pt(7, 20))
            p.addLine(to: pt(3, 23))
            p.addLine(to: pt(4.2, 18.8))
            p.addCurve(to: pt(9.2, 7), control1: pt(2.322, 14.161), control2: pt(4.561, 8.878))
            p.addCurve(to: pt(21, 12), control1: pt(13.839, 5.122), control2: pt(19.122, 7.361))
            p.closeSubpath()
        case .users:
            p.addEllipse(in: box(5.8, 4.8, 6.4, 6.4))
            p.move(to: pt(3.5, 20))
            p.addCurve(to: pt(9, 14.5), control1: pt(3.5, 16.962), control2: pt(5.962, 14.5))
            p.addCurve(to: pt(14.5, 20), control1: pt(12.038, 14.5), control2: pt(14.5, 16.962))
            p.move(to: pt(16, 5.5))
            p.addCurve(to: pt(17.923, 8.3), control1: pt(17.159, 5.946), control2: pt(17.923, 7.059))
            p.addCurve(to: pt(16, 11.1), control1: pt(17.923, 9.541), control2: pt(17.159, 10.654))
            p.move(to: pt(17, 14.5))
            p.addCurve(to: pt(20.5, 20), control1: pt(19.245, 15.37), control2: pt(20.663, 17.598))
        case .shield:
            p.move(to: pt(12, 3))
            p.addLine(to: pt(5, 6))
            p.addLine(to: pt(5, 12))
            p.addCurve(to: pt(12, 21), control1: pt(5, 16.2), control2: pt(7.9, 19.9))
            p.addCurve(to: pt(19, 12), control1: pt(16.1, 19.9), control2: pt(19, 16.2))
            p.addLine(to: pt(19, 6))
            p.addLine(to: pt(12, 3))
            p.closeSubpath()
            p.move(to: pt(9, 12))
            p.addLine(to: pt(11, 14))
            p.addLine(to: pt(15, 10))
        }
        return p
    }
}
