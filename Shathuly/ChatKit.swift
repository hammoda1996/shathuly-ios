import Photos
import SwiftUI
import UIKit

// MARK: - قطعُ المحادثات — كـ`ChatKit.kt` في أندرويد

/// أيقوناتُ المحادثات.
enum Ci {
    private static func c(_ x: CGFloat, _ y: CGFloat, _ r: CGFloat) -> String { "M \(x - r) \(y) a \(r) \(r) 0 1 0 \(2 * r) 0 a \(r) \(r) 0 1 0 \(-2 * r) 0 " }
    private static func r(_ x: CGFloat, _ y: CGFloat, _ w: CGFloat, _ h: CGFloat, _ q: CGFloat) -> String {
        "M \(x + q) \(y) h \(w - 2 * q) a \(q) \(q) 0 0 1 \(q) \(q) v \(h - 2 * q) a \(q) \(q) 0 0 1 \(-q) \(q) h \(2 * q - w) a \(q) \(q) 0 0 1 \(-q) \(-q) v \(2 * q - h) a \(q) \(q) 0 0 1 \(q) \(-q) Z "
    }
    static let newChat = Mark("M21 15a2 2 0 0 1-2 2H7l-4 4V5a2 2 0 0 1 2-2h14a2 2 0 0 1 2 2Z M12 7v6M9 10h6")
    static let newRoom = Mark("M18 21a8 8 0 0 0-16 0 " + c(10, 8, 5) + "M22 20c0-3.4-2-6.5-4-8a5 5 0 0 0-.5-8.5")
    static let pin = Mark("M12 17v5M9 10.8a2 2 0 0 1-1.1 1.8l-1.8.9A2 2 0 0 0 5 15.2V16a1 1 0 0 0 1 1h12a1 1 0 0 0 1-1v-.8a2 2 0 0 0-1.1-1.8l-1.8-.9A2 2 0 0 1 15 10.8V7a1 1 0 0 1 1-1 2 2 0 0 0 0-4H8a2 2 0 0 0 0 4 1 1 0 0 1 1 1Z", stroke: 1.9)
    static let mute = Mark("M8.7 3A6 6 0 0 1 18 8a21 21 0 0 0 .6 5M17 17H3s3-2 3-9a4.7 4.7 0 0 1 .3-1.7M10.3 21a1.9 1.9 0 0 0 3.4 0M2 2l20 20", stroke: 1.9)
    static let archive = Mark(r(2, 3, 20, 5, 1) + "M4 8v11a2 2 0 0 0 2 2h12a2 2 0 0 0 2-2V8M10 12h4")
    static let checks = Mark("M18 6 7 17l-5-5M22 10l-7.5 7.5L13 16", stroke: 1.9)
    static let leave = Mark("M9 21H5a2 2 0 0 1-2-2V5a2 2 0 0 1 2-2h4M16 17l5-5-5-5M21 12H9")
    static let trash = Mark("M3 6h18M19 6v14a2 2 0 0 1-2 2H7a2 2 0 0 1-2-2V6M8 6V4a2 2 0 0 1 2-2h4a2 2 0 0 1 2 2v2M10 11v6M14 11v6")
    static let more = Mark(c(12, 5, 1) + c(12, 12, 1) + c(12, 19, 1), stroke: 1.9)
    static let clip = Mark("M16 6l-8.4 8.6a2 2 0 0 0 2.8 2.8l8.4-8.4a4 4 0 0 0-5.6-5.6l-8.5 8.4a6 6 0 0 0 8.5 8.5L22 12", stroke: 1.9)
    static let mic = Mark("M12 2a3 3 0 0 0-3 3v7a3 3 0 0 0 6 0V5a3 3 0 0 0-3-3Z M19 10v2a7 7 0 0 1-14 0v-2M12 19v3", stroke: 1.9)
    static let send = Mark("M9.5 21.7a.5.5 0 0 1-.9 0l-6.5-19a.5.5 0 0 1 .6-.6l19 6.5a.5.5 0 0 1 0 .9l-7.9 3.2a2 2 0 0 0-1.1 1.1z M2.1 2.1l11 11", stroke: 1.9)
    static let smile = Mark(c(12, 12, 10) + "M8 14s1.5 2 4 2 4-2 4-2M9 9h.01M15 9h.01", stroke: 1.9)
    static let reply = Mark("M15 17l5-5-5-5M4 18v-2a4 4 0 0 1 4-4h12", stroke: 1.9)
    static let forward = Mark("M9 17l-5-5 5-5M20 18v-2a4 4 0 0 0-4-4H4", stroke: 1.9)
    static let copy = Mark(r(8, 8, 14, 14, 2) + "M4 16c-1.1 0-2-.9-2-2V4c0-1.1.9-2 2-2h10c1.1 0 2 .9 2 2", stroke: 1.9)
    static let download = Mark("M12 15V3M21 15v4a2 2 0 0 1-2 2H5a2 2 0 0 1-2-2v-4M7 10l5 5 5-5", stroke: 1.9)
    static let mark = Mark("M19 21l-7-4-7 4V5a2 2 0 0 1 2-2h10a2 2 0 0 1 2 2Z", stroke: 1.9)
    static let marked = Mark("M19 21l-7-4-7 4V5a2 2 0 0 1 2-2h10a2 2 0 0 1 2 2Z", fill: true)
    static let flag = Mark("M4 15s1-1 4-1 5 2 8 2 4-1 4-1V3s-1 1-4 1-5-2-8-2-4 1-4 1zM4 22v-7", stroke: 1.9)
    static let ban = Mark(c(12, 12, 9) + "M5.7 5.7l12.6 12.6", stroke: 1.9)
    static let play = Mark("M7 4.5v15a1 1 0 0 0 1.5.9l12-7.5a1 1 0 0 0 0-1.7l-12-7.5A1 1 0 0 0 7 4.5Z", fill: true)
    static let pause = Mark(r(6, 4, 4, 16, 1) + r(14, 4, 4, 16, 1), fill: true)
    static let stop = Mark(r(6, 6, 12, 12, 2), fill: true)
    static let lock = Mark(r(4, 11, 16, 11, 2) + "M8 11V7a4 4 0 0 1 8 0v4", stroke: 1.9)
    static let file = Mark("M15 2H6a2 2 0 0 0-2 2v16a2 2 0 0 0 2 2h12a2 2 0 0 0 2-2V7Z M14 2v4a2 2 0 0 0 2 2h4", stroke: 1.9)
    static let image = Mark(r(3, 3, 18, 18, 2) + c(9, 9, 2) + "M21 15l-3.1-3.1a2 2 0 0 0-2.8 0L6 21", stroke: 1.9)
}

let emerald = Color(hex: 0x059669)

extension Palette {
    /// أخضرُ الحضور والقراءة — يُقرأ على البطاقة في الوضعين.
    var live: Color { Color(hex: dark ? 0x34D399 : 0x047857) }
}

extension Clock {
    /// «آخر ظهور قبل ٥ دقيقة» تحت الاسم في المحادثة.
    static func lastSeen(_ d: Date) -> String {
        let s = ago(d)
        return s == "الآن" ? "آخر ظهور منذ لحظات" : "آخر ظهور " + s
    }

    /// وقتُ آخر رسالةٍ في القائمة: الساعةُ لليوم، ثمّ «أمس»، ثمّ اسمُ اليوم، ثمّ التاريخ.
    static func short(_ d: Date) -> String {
        let cal = Calendar.current
        let days = cal.dateComponents([.day], from: cal.startOfDay(for: d), to: cal.startOfDay(for: now())).day ?? 0
        if days == 1 { return "أمس" }
        let f = DateFormatter()
        f.locale = Locale(identifier: "ar_EG@numbers=arab")
        f.dateFormat = days <= 0 ? "h:mm a" : days < 7 ? "EEEE"
            : cal.component(.year, from: d) == cal.component(.year, from: now()) ? "d/M" : "d/M/yy"
        return f.string(from: d)
    }

    static func day(_ d: Date) -> String {
        let f = DateFormatter()
        f.calendar = Calendar(identifier: .gregorian)
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "yyyy-MM-dd"
        return f.string(from: d)
    }
}

/// وجهُ الغرفة: صورتُها أو «#» على ذهبيٍّ خفيف.
struct RoomFace: View {
    @Environment(\.palette) private var p
    let url: String
    let size: CGFloat

    var body: some View {
        if url.isEmpty {
            Text("#").font(.display(size: Swift.max(12, size / 2.6))).foregroundColor(p.gold600)
                .frame(width: size, height: size)
                .background(Circle().fill(p.gold500.opacity(0.15)))
                .accessibilityHidden(true)
        } else {
            Face(name: "#", url: url, size: size)
        }
    }
}

struct ConvFace: View {
    let c: Conversation
    let size: CGFloat
    var body: some View {
        if c.isRoom { RoomFace(url: c.avatar, size: size) } else { Face(name: c.name, url: c.otherAvatar, size: size, online: c.otherOnline) }
    }
}

/// عددٌ في دائرة — ما لم يُقرأ.
struct CountDot: View {
    let n: Int
    var bg: Color = emerald
    var fg: Color = .white

    var body: some View {
        Text(n > 0 ? arNum(n) : "").font(.app(size: 11, weight: .bold)).foregroundColor(fg)
            .padding(.horizontal, 5).frame(minWidth: 20, minHeight: 20).background(Capsule().fill(bg))
    }
}

/// سطرُ اختيارٍ في نافذة: وجهٌ واسمٌ وما يتلوه.
struct PickRow<Lead: View, Tail: View>: View {
    @Environment(\.palette) private var p
    let name: String
    var height: CGFloat = 52
    var size: CGFloat = 15
    @ViewBuilder let face: () -> Lead
    @ViewBuilder let tail: () -> Tail
    let tap: () -> Void

    var body: some View {
        Button(action: tap) {
            HStack(spacing: 12) {
                face()
                Text(name).font(.app(size: size, weight: .bold)).foregroundColor(p.b800).lineLimit(1).lead()
                tail()
            }
            .padding(.horizontal, 12).frame(minHeight: height).contentShape(Rectangle())
        }
        .buttonStyle(Pressable())
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isButton)
    }
}

/// أعضاءُ الملتقى للاختيار منهم — بحثٌ وستّون سطراً على الأكثر.
struct PeoplePicker<Tail: View>: View {
    @EnvironmentObject private var repo: Repo
    @Environment(\.palette) private var p
    var hide: Set<String> = []
    var only: (MemberRow) -> Bool = { _ in true }
    var empty = "لا أحد بهذا الاسم."
    @ViewBuilder let tail: (MemberRow) -> Tail
    let pick: (MemberRow) -> Void
    @State private var term = ""
    @State private var me = ""

    var body: some View {
        VStack(spacing: 8) {
            SearchBox(hint: "ابحث عن عضو...", text: $term)
            if let all = repo.members {
                let found = all.filter { $0.id != me && !hide.contains($0.id) && only($0) && (term.isEmpty || Arabic.contains($0.name, term)) }
                    .sorted { Arabic.less($0.name, $1.name) }
                LazyVStack(spacing: 0) {
                    ForEach(Array(found.prefix(60).enumerated()), id: \.element.id) { i, m in
                        if i > 0 { Hr() }
                        PickRow(name: m.name.isEmpty ? "عضو" : m.name, face: { Face(name: m.name, url: m.avatar, size: 36, online: m.online) },
                                tail: { tail(m) }) { pick(m) }
                    }
                    if found.isEmpty { Text(empty).font(.app(size: 14)).foregroundColor(p.b600).padding(16) }
                }
                .flat(radius: 12)
                if found.count > 60 {
                    Text("اكتب الاسم لتظهر البقيّة (\(arNum(found.count - 60))).").font(.app(size: 12)).foregroundColor(p.b600)
                }
            } else if repo.membersError.isEmpty {
                Spinner(size: 26, color: p.b500).frame(maxWidth: .infinity).padding(.vertical, 32)
            } else {
                Text("تعذّر جلب الأعضاء — تحقّق من الاتّصال").font(.app(size: 14)).foregroundColor(p.errFg).padding(.vertical, 24)
            }
        }
        .task {
            me = await Me.id()
            await repo.refreshMembersIfStale()
        }
    }
}

/// أعضاءُ غرفة.
struct RoomMembersSheet: View {
    @EnvironmentObject private var shell: Shell
    @Environment(\.palette) private var p
    @Environment(\.dismiss) private var dismiss
    let roomId: String
    let title: String
    @State private var got: [RoomPerson]?
    @State private var failed = false
    @State private var term = ""

    var body: some View {
        SheetBox(title: "أعضاء «\(title)»") {
            if let got {
                let shown = got.filter { term.isEmpty || Arabic.contains($0.name, term) }
                Text("\(arNum(got.count)) عضو").font(.app(size: 12)).foregroundColor(p.b600).padding(.bottom, 8)
                if got.count > 8 { SearchBox(hint: "ابحث بالاسم...", text: $term).padding(.bottom, 8) }
                LazyVStack(spacing: 0) {
                    ForEach(Array(shown.enumerated()), id: \.element.id) { i, m in
                        if i > 0 { Hr() }
                        PickRow(name: m.name, height: 54, size: 14, face: { Face(name: m.name, url: m.avatar, size: 34, online: m.online) },
                                tail: { if m.manager { ManagerTag() } }) {
                            dismiss()
                            shell.go("/members/\(m.id)")
                        }
                    }
                }
                if shown.isEmpty {
                    Text(term.isEmpty ? "لا أعضاء بعد." : "لا أحد يوافق بحثك.").font(.app(size: 13)).foregroundColor(p.b600)
                        .frame(maxWidth: .infinity).padding(.vertical, 24)
                }
            } else if failed {
                Text("تعذّر جلب الأعضاء — تحقّق من الاتّصال").font(.app(size: 14)).foregroundColor(p.errFg)
                    .frame(maxWidth: .infinity).padding(.vertical, 16)
            } else {
                Spinner(size: 26, color: p.b500).frame(maxWidth: .infinity).padding(.vertical, 24)
            }
        }
        .task {
            do { got = RoomPerson.parse(try await Net.get("/api/chat/rooms/\(roomId)/members").arr("members")) } catch { failed = true }
        }
    }
}

struct ManagerTag: View {
    @Environment(\.palette) private var p
    var body: some View {
        Text("مدير").font(.app(size: 11, weight: .bold)).foregroundColor(p.gold600)
            .padding(.horizontal, 8).padding(.vertical, 2).background(Capsule().fill(p.gold500.opacity(0.15)))
    }
}

struct RoomPerson: Identifiable, Hashable {
    let id: String
    let name: String
    let avatar: String
    let manager: Bool
    let online: Bool

    static func parse(_ a: [JSON]) -> [RoomPerson] {
        a.compactMap { m in
            let id = m.str("id")
            if id.isEmpty { return nil }
            return RoomPerson(id: id, name: m.str("full_name").isEmpty ? "عضو" : m.str("full_name"), avatar: m.str("avatar_url"),
                              manager: m.bool("is_manager"), online: m.bool("online"))
        }
    }
}

/// يحفظ صورةً في معرض الصور.
@MainActor
func savePicture(_ url: URL) {
    Task {
        guard let got = try? await URLSession.shared.data(from: url), let img = UIImage(data: got.0) else { return Toast.show("تعذّر تنزيل الصورة") }
        let ok = await PHPhotoLibrary.requestAuthorization(for: .addOnly)
        guard ok == .authorized || ok == .limited else { return Toast.show("لم يُسمح بالحفظ في الصور — فعّله من إعدادات الجهاز") }
        do {
            try await PHPhotoLibrary.shared().performChanges { PHAssetChangeRequest.creationRequestForAsset(from: img) }
            Toast.show("حُفظت الصورة في معرض صورك")
        } catch { Toast.show("تعذّر حفظ الصورة") }
    }
}
