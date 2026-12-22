import SwiftUI

// MARK: - النموذج — كـ`ConversationsData` و`RoomsData` في أندرويد

struct Conversation: Identifiable, Hashable {
    let id: String
    let type: String
    let title: String
    let avatar: String
    let otherName: String
    let otherAvatar: String
    let otherOnline: Bool
    let lastMessage: String
    let lastAt: Date?
    let unread: Int
    var pinned = false
    var muted = false
    var archived = false
    var marked = false
    var lastMine = false
    var lastKind = ""
    var lastStatus = ""
    var isManager = false

    /// ما لم يُقرأ — والمعلَّمةُ «غير مقروءة» تُعدّ واحدة.
    var unreadMark: Int { unread + (marked && unread == 0 ? 1 : 0) }

    var isRoom: Bool { type == "room" }
    var name: String { isRoom ? (title.isEmpty ? "غرفة" : title) : (otherName.isEmpty ? "عضو" : otherName) }
    var face: String { isRoom ? avatar : otherAvatar }

    static func parseList(_ o: JSON) -> [Conversation] {
        o.arr("conversations").compactMap { c in
            let id = c.str("id")
            if id.isEmpty { return nil }
            return Conversation(
                id: id, type: c.str("type").isEmpty ? "dm" : c.str("type"), title: c.str("title"),
                avatar: c.str("avatar_url"), otherName: c.str("other_name"), otherAvatar: c.str("other_avatar"),
                otherOnline: c.bool("other_online"), lastMessage: c.str("last_message"),
                lastAt: Clock.parse(c.str("last_at")), unread: c.int("unread"),
                pinned: c.bool("pinned"), muted: c.bool("muted"), archived: c.bool("archived"), marked: c.bool("marked_unread"),
                lastMine: c.bool("last_mine"), lastKind: c.str("last_kind"), lastStatus: c.str("last_status"),
                isManager: c.bool("is_manager")
            )
        }
    }
}

struct Room: Identifiable, Hashable {
    let id: String
    let title: String
    let avatar: String
    let approval: Bool
    let membersCount: Int
    let isManager: Bool
    let isMember: Bool
    var requested: Bool
    let pendingCount: Int

    static func parseList(_ o: JSON) -> [Room] {
        o.arr("rooms").compactMap { r in
            let id = r.str("id")
            if id.isEmpty { return nil }
            return Room(
                id: id, title: r.str("title"), avatar: r.str("avatar_url"), approval: r.bool("approval"),
                membersCount: r.int("members_count"), isManager: r.bool("is_manager"),
                isMember: r.bool("is_member"), requested: r.bool("requested"), pendingCount: r.int("pending_count")
            )
        }
    }
}

// MARK: - الشاشة

/// المحادثاتُ أصليّةً — كصفحة الموقع و`ChatList.kt`: بحثٌ في الأسماء والرسائل، وبطاقةُ الشيخ،
/// و«محادثاتي» و«الغرف»، والمؤرشفةُ والتثبيتُ والكتم.
struct ChatListView: View {
    @EnvironmentObject private var repo: Repo
    @EnvironmentObject private var shell: Shell
    @Environment(\.palette) private var p
    @State private var tab = 0
    @State private var archived = false
    @State private var q = ""
    @State private var hits: [String: String] = [:]
    @State private var sheikhBusy = false
    @State private var joining = ""
    @State private var gone: Gone?
    @State private var pop: Pop?

    /// ما يُغادَر أو يُحذف — بعد سؤاله.
    private struct Gone {
        let id: String
        let name: String
        let room: Bool
        let wipe: Bool
    }

    private enum Pop: Identifiable {
        case chat, room, members(Room), manage(Room)
        var id: String {
            switch self {
            case .chat: return "chat"
            case .room: return "room"
            case .members(let r): return "m" + r.id
            case .manage(let r): return "g" + r.id
            }
        }
    }

    /// المشرفون ومسؤولُ المذاكرات: لهم «غرفة جديدة» و«مراسلة الشيخ» — كالموقع (`canCreateRooms`).
    private var canRooms: Bool { shell.isAdmin || repo.snap?.isAdmin == true || repo.snap?.canCreateRooms == true }
    private var isAdmin: Bool { shell.isAdmin || repo.snap?.isAdmin == true }
    private var sheikh: String { Keep.get("sheikh").isEmpty ? "الشيخ" : Keep.get("sheikh") }

    var body: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 12) {
                head
                search
                if canRooms && repo.snap?.isSheikh != true && q.isEmpty { sheikhCard }
                tabs
                VStack(spacing: 0) { if tab == 0 { chats } else { rooms } }.flat()
            }
            .padding(.horizontal, 16)
            .padding(.top, 16).padding(.bottom, 24)
            .frame(maxWidth: 720)
            .frame(maxWidth: .infinity)
        }
        .scrollDismissesKeyboard(.immediately)
        .background(PageBg())
        .refreshable { await repo.refreshChat() }
        .task { await repo.refreshChat() }
        .task(id: q) { await find() }
        .onAppear { if shell.query["tab"] == "rooms" { tab = 1 } }
        .sheet(item: $pop) { x in
            Group {
                switch x {
                case .chat: NewChatSheet()
                case .room: NewRoomSheet()
                case .members(let r): RoomMembersSheet(roomId: r.id, title: r.title.isEmpty ? "غرفة" : r.title)
                case .manage(let r): RoomManageSheet(room: r)
                }
            }
            .environment(\.palette, p)
        }
        .confirmationDialog(question, isPresented: Binding(get: { gone != nil }, set: { if !$0 { gone = nil } }), titleVisibility: .visible) {
            Button(gone?.wipe == true ? "نعم، احذف" : gone?.room == true ? "مغادرة" : "إزالة", role: .destructive) {
                if let g = gone { Task { await leave(g) } }
            }
            Button("إلغاء", role: .cancel) {}
        }
    }

    private var question: String {
        guard let g = gone else { return "" }
        if g.wipe { return "ستُحذف \(g.room ? "غرفة" : "محادثة") «\(g.name)» مع كل رسائلها، ولا يمكن استرجاعها." }
        return g.room ? "مغادرة غرفة «\(g.name)»؟ يمكنك الانضمام إليها من جديد من تبويب الغرف."
            : "إزالة محادثة «\(g.name)» من قائمتك؟ يمكنك فتحها من جديد بمراسلة العضو."
    }

    // MARK: الرأس

    private var head: some View {
        HStack(spacing: 8) {
            Text("المحادثات").font(.display(size: 17)).foregroundColor(p.b800).lineLimit(1).lead()
            square(Ci.newChat, "محادثةٌ جديدة") { pop = .chat }
            if canRooms { square(Ci.newRoom, "غرفةٌ جديدة") { pop = .room } }
        }
        .frame(minHeight: 40)
    }

    private func square(_ mark: Mark, _ label: String, _ tap: @escaping () -> Void) -> some View {
        Button(action: tap) { Glyph(mark, 18, p.b700).frame(width: 40, height: 40).flat(radius: 12).tapArea(2) }
            .buttonStyle(Pressable()).accessibilityLabel(label)
    }

    private var search: some View {
        HStack(spacing: 8) {
            Glyph(Ic.search, 16, p.b600)
            TextField("ابحث في المحادثات والرسائل...", text: $q).font(.app(size: 16)).foregroundColor(p.b800)
                .submitLabel(.search).autocorrectionDisabled()
            if !q.isEmpty { GlyphButton(Ic.close, "امسح البحث", size: 16, box: 36, color: p.b600) { q = "" } }
        }
        .padding(.leading, 12).padding(.trailing, 4).frame(height: 44)
        .flat(radius: 12)
    }

    /// يسأل الخادمَ عمّا في الرسائل بعد أن يقف عن الكتابة.
    private func find() async {
        hits = [:]
        let term = q.trimmingCharacters(in: .whitespaces)
        guard term.count >= 2, !Demo.on else { return }
        try? await Task.sleep(nanoseconds: 300_000_000)
        if Task.isCancelled { return }
        let enc = term.addingPercentEncoding(withAllowedCharacters: .alphanumerics) ?? ""
        guard let o = try? await Net.get("/api/chat/conversations?q=" + enc), !Task.isCancelled else { return }
        var out: [String: String] = [:]
        for h in o.arr("hits") { out[h.str("conversation_id")] = h.str("content") }
        hits = out
    }

    private var sheikhCard: some View {
        Button { Task { await openSheikh() } } label: {
            HStack(spacing: 12) {
                IconTile(mark: Mi.shield, tint: p.gold600, bg: p.gold500.opacity(0.15), box: 40, size: 20, radius: 20)
                VStack(alignment: .leading, spacing: 0) {
                    Text("مراسلة \(sheikh)").font(.app(size: 15, weight: .bold)).foregroundColor(p.b800).lineLimit(1)
                    Text("محادثةٌ خاصّة للسؤال والمتابعة").font(.app(size: 12)).foregroundColor(p.b600).lineLimit(1)
                }
                .lead()
                if sheikhBusy { Spinner(size: 18, color: p.gold600) } else { Glyph(Ic.chevron, 16, p.gold600) }
            }
            .padding(.horizontal, 12).padding(.vertical, 8).frame(minHeight: 56)
            .flat(p.gold500.opacity(0.07), line: p.gold500.opacity(0.3))
        }
        .buttonStyle(Pressable())
        .disabled(sheikhBusy)
    }

    private var tabs: some View {
        let list = repo.conversations ?? []
        let counts = [list.filter { !$0.archived && !$0.muted }.reduce(0) { $0 + $1.unreadMark },
                      (repo.rooms ?? []).filter(\.isManager).reduce(0) { $0 + $1.pendingCount }]
        return HStack(spacing: 4) {
            ForEach(Array(["محادثاتي", "الغرف"].enumerated()), id: \.offset) { i, label in
                let on = tab == i
                Button {
                    tab = i
                    archived = false
                } label: {
                    HStack(spacing: 6) {
                        Text(label).font(.app(size: 14, weight: .bold)).foregroundColor(on ? p.onPrimary : p.b700)
                        if counts[i] > 0 { CountDot(n: counts[i], bg: on ? .white : emerald, fg: on ? Color(hex: 0x205C49) : .white) }
                    }
                    .frame(maxWidth: .infinity, minHeight: 38)
                    .background(RoundedRectangle(cornerRadius: 8).fill(on ? p.primary : .clear))
                    .tapArea(3)
                }
                .buttonStyle(Pressable())
                .accessibilityAddTraits(on ? .isSelected : [])
            }
        }
        .padding(4)
        .flat(radius: 12)
    }

    // MARK: محادثاتي

    @ViewBuilder
    private var chats: some View {
        let all = repo.conversations ?? []
        let old = all.filter(\.archived)
        if archived && q.isEmpty {
            Button { archived = false } label: {
                HStack(spacing: 8) {
                    Glyph(Ic.prev, 16, p.b700)
                    Text("المؤرشفة (\(arNum(old.count)))").font(.app(size: 14, weight: .bold)).foregroundColor(p.b700).lead()
                }
                .padding(.horizontal, 12).frame(minHeight: 44).contentShape(Rectangle())
            }
            .buttonStyle(Pressable())
            Hr()
        } else if !archived && q.isEmpty && !old.isEmpty {
            Button { archived = true } label: {
                HStack(spacing: 12) {
                    Glyph(Ci.archive, 20, p.b600).frame(width: 46, height: 40)
                    Text("المؤرشفة").font(.app(size: 14, weight: .bold)).foregroundColor(p.b700).lead()
                    Text(arNum(old.count)).font(.app(size: 12)).foregroundColor(p.b600)
                }
                .padding(.horizontal, 12).frame(minHeight: 48).contentShape(Rectangle())
            }
            .buttonStyle(Pressable())
            Hr()
        }
        let shown = shownChats(all)
        ForEach(Array(shown.enumerated()), id: \.element.id) { i, c in
            if i > 0 { Hr() }
            convRow(c, q.isEmpty || Arabic.contains(c.name, q) ? "" : hits[c.id] ?? "")
        }
        if shown.isEmpty {
            if repo.conversations == nil && repo.chatError.isEmpty { waiting } else {
                blank(repo.conversations == nil ? "تعذّر جلب المحادثات — تحقّق من الاتّصال."
                    : !q.isEmpty ? "لا محادثةَ ولا رسالةَ بهذا."
                    : archived ? "لا محادثاتٍ مؤرشفة."
                    : "لا توجد محادثات بعد — ابدأ محادثةً بالزرّ في الأعلى، أو من صفحة الأعضاء.")
            }
        }
    }

    private func shownChats(_ all: [Conversation]) -> [Conversation] {
        q.isEmpty ? all.filter { $0.archived == archived } : all.filter { Arabic.contains($0.name, q) || hits[$0.id] != nil }
    }

    private var waiting: some View { Spinner(size: 26, color: p.b500).frame(maxWidth: .infinity).padding(.vertical, 32) }

    private func blank(_ t: String) -> some View {
        Text(t).font(.app(size: 14)).foregroundColor(p.b600).lineSpacing(5).multilineTextAlignment(.center)
            .frame(maxWidth: .infinity).padding(32)
    }

    private func preview(_ c: Conversation) -> String {
        if c.lastMessage.isEmpty && c.lastKind.isEmpty { return c.isRoom ? "لا رسائل بعد" : "" }
        if c.lastKind == "voice" { return "🎤 رسالةٌ صوتيّة" }
        if c.lastKind == "image" { return "📷 صورة" }
        return c.lastMessage.replacingOccurrences(of: "\n", with: " ")
    }

    private func convRow(_ c: Conversation, _ found: String) -> some View {
        let bold = c.unreadMark > 0
        let text = found.isEmpty ? preview(c) : found.replacingOccurrences(of: "\n", with: " ")
        return HStack(spacing: 0) {
            Button { shell.go("/chat/\(c.id)") } label: {
                HStack(spacing: 12) {
                    ConvFace(c: c, size: 46)
                    VStack(alignment: .leading, spacing: 2) {
                        HStack(alignment: .top, spacing: 8) {
                            Text(c.name).font(.app(size: 15, weight: .bold)).foregroundColor(p.b800).lineLimit(2).multilineTextAlignment(.leading).lead()
                            if let at = c.lastAt {
                                Text(Clock.short(at)).font(.app(size: 11, weight: bold ? .bold : .regular)).foregroundColor(bold ? p.live : p.b600).padding(.top, 2)
                            }
                        }
                        HStack(spacing: 6) {
                            if c.lastMine && !c.lastStatus.isEmpty {
                                Glyph(c.lastStatus == "sent" ? Ic.check : Ci.checks, 16, c.lastStatus == "read" ? (p.dark ? p.live : emerald) : p.b500)
                            }
                            Text(!found.isEmpty ? "«\(text)»" : c.lastMine && c.isRoom ? "أنت: \(text)" : text)
                                .font(.app(size: 13, weight: bold ? .bold : .regular))
                                .foregroundColor(bold ? p.b800 : found.isEmpty ? p.b600 : p.b700).lineLimit(1).lead()
                            if c.muted { Glyph(Ci.mute, 14, p.b500) }
                            if c.pinned { Glyph(Ci.pin, 14, p.b500) }
                            if bold { CountDot(n: c.unread, bg: c.muted ? p.b400 : emerald).accessibilityLabel("\(arNum(c.unreadMark)) غير مقروءة") }
                        }
                    }
                }
                .padding(.leading, 12).padding(.vertical, 8).frame(minHeight: 64).contentShape(Rectangle())
            }
            .buttonStyle(Pressable())
            .accessibilityElement(children: .combine)
            .accessibilityAddTraits(.isButton)
            Menu { convMenu(c) } label: { dots(48) }.accessibilityLabel("خيارات: \(c.name)")
        }
        .contextMenu { convMenu(c) }
    }

    private func dots(_ h: CGFloat) -> some View {
        Text("⋯").font(.app(size: 20)).foregroundColor(p.b500).frame(width: 40, height: h).contentShape(Rectangle())
    }

    @ViewBuilder
    private func convMenu(_ c: Conversation) -> some View {
        let r = c.isRoom ? repo.rooms?.first { $0.id == c.id } : nil
        let runs = c.isRoom && (c.isManager || r?.isManager == true)
        if !c.archived {
            Button { prefs(c, "pinned", !c.pinned) } label: { Label(c.pinned ? "إلغاء التثبيت" : "تثبيت في الأعلى", systemImage: c.pinned ? "pin.slash" : "pin") }
        }
        Button { prefs(c, "unread", c.unreadMark == 0) } label: { Label(c.unreadMark > 0 ? "تعليمها مقروءة" : "تعليمها غير مقروءة", systemImage: "envelope.open") }
        Button { prefs(c, "muted", !c.muted) } label: { Label(c.muted ? "إلغاء الكتم" : "كتم الإشعارات", systemImage: c.muted ? "bell" : "bell.slash") }
        Button { prefs(c, "archived", !c.archived) } label: { Label(c.archived ? "إخراجها من الأرشيف" : "أرشفة", systemImage: "archivebox") }
        if runs, let r { Button { pop = .manage(r) } label: { Label("إدارة الغرفة", systemImage: "gearshape") } }
        Button(role: .destructive) { gone = Gone(id: c.id, name: c.name, room: c.isRoom, wipe: false) } label: {
            Label(c.isRoom ? "مغادرة الغرفة" : "إزالتها من قائمتي", systemImage: "rectangle.portrait.and.arrow.right")
        }
        if runs || (!c.isRoom && isAdmin) {
            Button(role: .destructive) { gone = Gone(id: c.id, name: c.name, room: c.isRoom, wipe: true) } label: {
                Label(c.isRoom ? "حذف الغرفة نهائياً…" : "حذف المحادثة نهائياً…", systemImage: "trash")
            }
        }
    }

    // MARK: الغرف

    @ViewBuilder
    private var rooms: some View {
        let shown = (repo.rooms ?? []).filter { Arabic.contains($0.title, q) }
        ForEach(Array(shown.enumerated()), id: \.element.id) { i, r in
            if i > 0 { Hr() }
            roomRow(r)
        }
        if shown.isEmpty {
            if repo.rooms == nil && repo.chatError.isEmpty { waiting } else {
                blank(repo.rooms == nil ? "تعذّر جلب الغرف — تحقّق من الاتّصال." : !q.isEmpty ? "لا غرفةَ بهذا الاسم." : "لا توجد غرف بعد.")
            }
        }
    }

    private func roomRow(_ r: Room) -> some View {
        let title = r.title.isEmpty ? "غرفة" : r.title
        return HStack(spacing: 12) {
            RoomFace(url: r.avatar, size: 46)
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.app(size: 16, weight: .bold)).foregroundColor(p.b800).fixedSize(horizontal: false, vertical: true)
                Flow(spacing: 6, lineSpacing: 2) {
                    Button { pop = .members(r) } label: {
                        Text("\(arNum(r.membersCount)) عضو").underline().font(.app(size: 12, weight: .bold)).foregroundColor(p.b600).tapArea(8)
                    }
                    .buttonStyle(Pressable())
                    if r.approval { Text("· بموافقة").font(.app(size: 12)).foregroundColor(p.b600) }
                    if r.isManager { Text("· أنت مدير").font(.app(size: 12, weight: .bold)).foregroundColor(p.gold600) }
                    if r.isManager && r.pendingCount > 0 {
                        Text("\(arNum(r.pendingCount)) طلب").font(.app(size: 11, weight: .bold)).foregroundColor(p.dark ? Color(hex: 0x1F4233) : .white)
                            .padding(.horizontal, 6).background(Capsule().fill(p.fillGold))
                    }
                }
            }
            .lead()
            if r.isMember {
                small("دخول") { shell.go("/chat/\(r.id)") }
            } else if r.requested {
                Text("بانتظار الموافقة").font(.app(size: 12, weight: .bold)).foregroundColor(p.b700)
                    .padding(.horizontal, 10).padding(.vertical, 6).background(RoundedRectangle(cornerRadius: 8).fill(p.sand100))
            } else {
                small(joining == r.id ? "…" : r.approval ? "طلب الانضمام" : "انضمام") { Task { await join(r) } }
            }
            if r.isMember || r.isManager {
                Menu {
                    if r.isManager { Button { pop = .manage(r) } label: { Label("إدارة الغرفة", systemImage: "gearshape") } }
                    if r.isMember {
                        Button(role: .destructive) { gone = Gone(id: r.id, name: title, room: true, wipe: false) } label: {
                            Label("مغادرة الغرفة", systemImage: "rectangle.portrait.and.arrow.right")
                        }
                    }
                    if r.isManager {
                        Button(role: .destructive) { gone = Gone(id: r.id, name: title, room: true, wipe: true) } label: {
                            Label("حذف الغرفة نهائياً…", systemImage: "trash")
                        }
                    }
                } label: { dots(40) }
                    .accessibilityLabel("خيارات: \(title)")
                    .padding(.leading, -8)
            }
        }
        .padding(.leading, 12).padding(.trailing, r.isMember || r.isManager ? 4 : 12).padding(.vertical, 8)
    }

    private func small(_ label: String, _ tap: @escaping () -> Void) -> some View {
        Button(action: tap) {
            Text(label).font(.app(size: 13, weight: .bold)).foregroundColor(p.onPrimary).lineLimit(1)
                .padding(.horizontal, 12).frame(height: 36).background(RoundedRectangle(cornerRadius: 8).fill(p.primary)).tapArea(4)
        }
        .buttonStyle(Pressable())
    }

    // MARK: الأفعال

    private func prefs(_ c: Conversation, _ key: String, _ on: Bool) {
        Task {
            do {
                _ = try await Net.send("PATCH", "/api/chat/\(c.id)/prefs", [key: on])
                await repo.refreshChat()
            } catch { Toast.show(Net.message(error)) }
        }
    }

    private func join(_ r: Room) async {
        guard joining.isEmpty else { return }
        joining = r.id
        defer { joining = "" }
        do {
            let res = try await Net.send("POST", "/api/chat/rooms", ["id": r.id])
            await repo.refreshChat()
            if res.bool("joined") { shell.go("/chat/\(r.id)") } else { Toast.show("أُرسل طلبك، وسيصلك إشعارٌ حين يُقبل.") }
        } catch { Toast.show(Net.message(error)) }
    }

    private func leave(_ g: Gone) async {
        do {
            _ = try await Net.send("DELETE", "/api/chat/\(g.id)?mode=\(g.wipe ? "full" : "leave")")
            await repo.refreshChat()
        } catch { Toast.show(Net.message(error)) }
    }

    private func openSheikh() async {
        sheikhBusy = true
        defer { sheikhBusy = false }
        do {
            let res = try await Net.send("POST", "/api/chat/dm", ["sheikh": true])
            let id = res.str("id")
            if !id.isEmpty { shell.go("/chat/\(id)") }
        } catch { Toast.show(Net.message(error)) }
    }
}

// MARK: - محادثةٌ جديدة وغرفةٌ جديدة

private struct NewChatSheet: View {
    @EnvironmentObject private var shell: Shell
    @Environment(\.palette) private var p
    @Environment(\.dismiss) private var dismiss
    @State private var busy = ""

    var body: some View {
        SheetBox(title: "محادثةٌ جديدة") {
            PeoplePicker(tail: { m in if busy == m.id { Spinner(size: 18, color: p.b500) } }) { m in
                guard busy.isEmpty else { return }
                busy = m.id
                Task {
                    defer { busy = "" }
                    do {
                        let id = try await Net.send("POST", "/api/chat/dm", ["user_id": m.id]).str("id")
                        dismiss()
                        if !id.isEmpty { shell.go("/chat/\(id)") }
                    } catch { Toast.show(Net.message(error)) }
                }
            }
        }
    }
}

private struct NewRoomSheet: View {
    @EnvironmentObject private var repo: Repo
    @EnvironmentObject private var shell: Shell
    @Environment(\.palette) private var p
    @Environment(\.dismiss) private var dismiss
    @State private var name = ""
    @State private var picked = Set<String>()
    @State private var busy = false

    private var title: String { name.trimmingCharacters(in: .whitespaces) }

    var body: some View {
        SheetBox(title: "غرفةٌ جديدة", foot: AnyView(foot)) {
            Field(hint: "اسم الغرفة (مثال: حلقة حلب)", text: $name, max: 80)
            Text("أضف أعضاء (اختياري)").font(.app(size: 14, weight: .bold)).foregroundColor(p.b800).padding(.vertical, 12)
            PeoplePicker(tail: { m in tick(picked.contains(m.id)) }) { m in
                if picked.contains(m.id) { picked.remove(m.id) } else { picked.insert(m.id) }
            }
        }
    }

    private func tick(_ on: Bool) -> some View {
        RoundedRectangle(cornerRadius: 5).fill(on ? p.primary : p.surface)
            .overlay { if on { Glyph(Ic.check, 14, p.onPrimary) } else { RoundedRectangle(cornerRadius: 5).stroke(p.b300, lineWidth: 1.5) } }
            .frame(width: 20, height: 20)
            .accessibilityLabel(on ? "مختار" : "")
    }

    private var foot: some View {
        SolidButton(label: picked.isEmpty ? "إنشاء الغرفة" : "إنشاء الغرفة مع \(arNum(picked.count))", height: 48, wide: true, busy: busy) {
            guard !title.isEmpty else { return }
            busy = true
            Task {
                defer { busy = false }
                do {
                    let id = try await Net.send("POST", "/api/chat/conversations", ["title": title, "member_ids": Array(picked)]).str("id")
                    await repo.refreshChat()
                    dismiss()
                    if !id.isEmpty { shell.go("/chat/\(id)") }
                } catch { Toast.show(Net.message(error)) }
            }
        }
        .opacity(title.isEmpty ? 0.5 : 1)
        .disabled(title.isEmpty)
    }
}
