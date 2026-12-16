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
                lastAt: Clock.parse(c.str("last_at")), unread: c.int("unread")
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

/// المحادثاتُ أصليّةً — قائمةُ «محادثاتي» و«الغرف» كما في أندرويد: آخرُ رسالةٍ ووقتُها وما لم
/// يُقرأ، والانضمامُ إلى الغرف. والمحادثةُ نفسُها صفحةُ الموقع (بالصوت والصور والردود).
struct ChatListView: View {
    @EnvironmentObject private var repo: Repo
    @EnvironmentObject private var shell: Shell
    @Environment(\.palette) private var p
    @State private var tab = 0
    @State private var q = ""
    @State private var joining = ""

    var body: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 8) {
                HStack {
                    Text("المحادثات").font(.system(size: 21, weight: .bold)).foregroundColor(p.b800)
                    Spacer()
                    PillButton(label: "مراسلة الشيخ") { Task { await openSheikh() } }
                }
                HStack(spacing: 8) {
                    tabButton("محادثاتي", 0, badge: (repo.conversations ?? []).reduce(0) { $0 + $1.unread })
                    tabButton("الغرف", 1, badge: (repo.rooms ?? []).reduce(0) { $0 + $1.pendingCount })
                }
                .padding(.vertical, 4)
                searchBox
                if tab == 0 { conversations } else { rooms }
                StatusLine().padding(.top, 8)
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 16)
            .frame(maxWidth: 720)
            .frame(maxWidth: .infinity)
        }
        .scrollDismissesKeyboard(.interactively)
        .background(p.bg.ignoresSafeArea())
        .refreshable { await repo.refreshChat() }
        .task { await repo.refreshChat() }
        .onAppear { if shell.query["tab"] == "rooms" { tab = 1 } }
    }

    private func tabButton(_ label: String, _ i: Int, badge: Int) -> some View {
        Button { tab = i } label: {
            HStack(spacing: 6) {
                Text(label).font(.system(size: 14, weight: .bold))
                if badge > 0 {
                    Text("\(badge)").font(.system(size: 11, weight: .bold)).foregroundColor(.white)
                        .padding(.horizontal, 6).frame(minHeight: 18)
                        .background(Capsule().fill(p.gold500))
                }
            }
            .foregroundColor(tab == i ? .white : p.b600)
            .padding(.horizontal, 18).padding(.vertical, 8)
            .background(Capsule().fill(tab == i ? p.primary : p.b50))
        }
        .buttonStyle(Pressable())
    }

    private var searchBox: some View {
        HStack(spacing: 8) {
            Image(systemName: "magnifyingglass").foregroundColor(p.b400)
            TextField(tab == 0 ? "ابحث في محادثاتك" : "ابحث عن غرفة", text: $q).font(.system(size: 14))
            if !q.isEmpty {
                Button { q = "" } label: { Image(systemName: "xmark.circle.fill").foregroundColor(p.b300) }
            }
        }
        .padding(.horizontal, 12).padding(.vertical, 10)
        .background(RoundedRectangle(cornerRadius: 14).fill(p.surface))
        .overlay(RoundedRectangle(cornerRadius: 14).stroke(p.b100, lineWidth: 1))
    }

    // MARK: محادثاتي

    @ViewBuilder
    private var conversations: some View {
        if let all = repo.conversations {
            let list = all
                .filter { q.isEmpty || Arabic.contains($0.name + " " + $0.lastMessage, q) }
                .sorted { ($0.lastAt ?? .distantPast) > ($1.lastAt ?? .distantPast) }
            if list.isEmpty {
                EmptyCard(text: q.isEmpty ? "لا محادثات بعد — افتح صفحة عضوٍ لتراسله، أو انضمّ إلى غرفة." : "لا شيءَ يوافق بحثك.")
            } else {
                VStack(spacing: 0) {
                    ForEach(Array(list.enumerated()), id: \.element.id) { i, c in
                        if i > 0 { Rectangle().fill(p.b50).frame(height: 1).padding(.leading, 70) }
                        row(c)
                    }
                }
                .card()
            }
        } else {
            EmptyCard(text: repo.chatError.isEmpty ? "جارٍ الجلب…" : "\(repo.chatError) — اسحب الشاشةَ للأسفل لتُعاد المحاولة")
        }
    }

    private func row(_ c: Conversation) -> some View {
        Button { shell.go("/chat/\(c.id)") } label: {
            HStack(spacing: 12) {
                ZStack(alignment: .bottomLeading) {
                    if c.isRoom && c.face.isEmpty {
                        Image(systemName: "person.3.fill").font(.system(size: 16)).foregroundColor(p.b500)
                            .frame(width: 46, height: 46).background(Circle().fill(p.b100))
                    } else {
                        Avatar(url: c.face, size: 46)
                    }
                    if !c.isRoom && c.otherOnline {
                        Circle().fill(Color(hex: 0x10B981)).frame(width: 11, height: 11)
                            .overlay(Circle().stroke(p.surface, lineWidth: 2))
                    }
                }
                VStack(alignment: .leading, spacing: 3) {
                    HStack {
                        Text(c.name).font(.system(size: 14, weight: c.unread > 0 ? .heavy : .bold))
                            .foregroundColor(p.b800).lineLimit(1)
                        Spacer()
                        if let at = c.lastAt {
                            Text(Clock.ago(at)).font(.system(size: 10.5)).foregroundColor(c.unread > 0 ? p.gold600 : p.b400)
                        }
                    }
                    HStack {
                        Text(c.lastMessage.isEmpty ? (c.isRoom ? "غرفة" : "محادثةٌ جديدة") : c.lastMessage)
                            .font(.system(size: 12.5, weight: c.unread > 0 ? .semibold : .regular))
                            .foregroundColor(c.unread > 0 ? p.b700 : p.b500).lineLimit(1)
                        Spacer()
                        if c.unread > 0 {
                            Text(c.unread > 99 ? "99+" : "\(c.unread)").font(.system(size: 11, weight: .bold)).foregroundColor(.white)
                                .padding(.horizontal, 6).frame(minWidth: 20, minHeight: 20)
                                .background(Capsule().fill(p.primary))
                        }
                    }
                }
            }
            .padding(.horizontal, 14).padding(.vertical, 11)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    // MARK: الغرف

    @ViewBuilder
    private var rooms: some View {
        if let all = repo.rooms {
            let list = all.filter { q.isEmpty || Arabic.contains($0.title, q) }
            if list.isEmpty {
                EmptyCard(text: q.isEmpty ? "لا غرف بعد." : "لا شيءَ يوافق بحثك.")
            } else {
                ForEach(list) { r in roomCard(r) }
            }
        } else {
            EmptyCard(text: repo.chatError.isEmpty ? "جارٍ الجلب…" : repo.chatError)
        }
    }

    private func roomCard(_ r: Room) -> some View {
        HStack(spacing: 12) {
            if r.avatar.isEmpty {
                Image(systemName: "person.3.fill").font(.system(size: 16)).foregroundColor(p.b500)
                    .frame(width: 46, height: 46).background(Circle().fill(p.b100))
            } else {
                Avatar(url: r.avatar, size: 46)
            }
            VStack(alignment: .leading, spacing: 3) {
                Text(r.title.isEmpty ? "غرفة" : r.title).font(.system(size: 14, weight: .bold)).foregroundColor(p.b800).lineLimit(1)
                HStack(spacing: 6) {
                    Text("\(r.membersCount) عضواً").font(.system(size: 11.5)).foregroundColor(p.b500)
                    if r.approval { Chip(text: "بموافقة", color: p.b500, size: 10) }
                    if r.isManager { GoldChip(text: r.pendingCount > 0 ? "تديرها · \(r.pendingCount) طلب" : "تديرها") }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            if r.isMember {
                PillButton(label: "فتح") { shell.go("/chat/\(r.id)") }
            } else if r.requested {
                Text("طلبتَ الانضمام").font(.system(size: 11, weight: .semibold)).foregroundColor(p.gold600)
            } else {
                PillButton(label: joining == r.id ? "…" : (r.approval ? "طلب الانضمام" : "انضمام"), primary: true) {
                    Task { await join(r) }
                }
            }
        }
        .padding(.horizontal, 14).padding(.vertical, 12)
        .card()
    }

    private func join(_ r: Room) async {
        guard joining.isEmpty else { return }
        joining = r.id
        defer { joining = "" }
        let cookie = await Api.cookie()
        if let res = try? await Api.call("POST", "/api/chat/rooms", body: ["id": r.id], cookie: cookie) {
            await repo.refreshChat()
            if res.bool("joined") { shell.go("/chat/\(r.id)") }
        }
    }

    private func openSheikh() async {
        let cookie = await Api.cookie()
        if let res = try? await Api.call("POST", "/api/chat/dm", body: ["sheikh": true], cookie: cookie) {
            let id = res.str("id").isEmpty ? (res.obj("conversation")?.str("id") ?? res.str("conversation_id")) : res.str("id")
            if !id.isEmpty { shell.go("/chat/\(id)") }
        }
    }
}
