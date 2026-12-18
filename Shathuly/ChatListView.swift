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
    @State private var joining = ""
    @State private var sheikhBusy = false
    @State private var leaving: Conversation?
    @State private var removing: (id: String, name: String, room: Bool)?
    @State private var note = ""

    /// المشرفون ومسؤولُ المذاكرات: لهم «غرفة جديدة» و«مراسلة الشيخ» — كالموقع (`canCreateRooms`).
    /// لا `canRooms` من الخادم: ذاك «أيدير غرفةً الآن؟»، فيُحرم منه المسؤولُ قبل غرفته الأولى.
    private var canRooms: Bool { shell.isAdmin || repo.snap?.isAdmin == true || repo.snap?.canCreateRooms == true }
    private var isAdmin: Bool { shell.isAdmin || repo.snap?.isAdmin == true }

    var body: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 12) {
                HStack {
                    Text("المحادثات").font(.display(size: 20, weight: .bold)).foregroundColor(p.b800)
                    Spacer()
                    if canRooms {
                        Button("+ غرفة جديدة") { shell.goWeb("/chat") }
                            .font(.app(size: 12.5, weight: .semibold)).foregroundColor(p.b700)
                            .padding(.horizontal, 12).padding(.vertical, 7)
                    }
                }
                if canRooms && repo.snap?.isSheikh != true { sheikhCard }
                segmented
                FormNote(text: note)
                if tab == 0 { conversations } else { rooms }
                StatusLine().padding(.top, 8)
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 16)
            .frame(maxWidth: 720)
            .frame(maxWidth: .infinity)
        }
        .background(p.bg.ignoresSafeArea())
        .refreshable { await repo.refreshChat() }
        .task { await repo.refreshChat() }
        .onAppear { if shell.query["tab"] == "rooms" { tab = 1 } }
        .confirmationDialog(leaving.map { "إزالة «\($0.name)» من قائمتك؟" } ?? "",
                            isPresented: Binding(get: { leaving != nil }, set: { if !$0 { leaving = nil } }),
                            titleVisibility: .visible) {
            Button(leaving?.isRoom == true ? "مغادرة" : "إزالة", role: .destructive) {
                if let c = leaving { Task { await leave(c) } }
            }
            Button("إلغاء", role: .cancel) {}
        }
        .confirmationDialog(removing.map { "حذف \($0.room ? "الغرفة" : "المحادثة") «\($0.name)» نهائياً للجميع؟" } ?? "",
                            isPresented: Binding(get: { removing != nil }, set: { if !$0 { removing = nil } }),
                            titleVisibility: .visible) {
            Button("نعم، احذف", role: .destructive) {
                if let r = removing { Task { await remove(r.id) } }
            }
            Button("إلغاء", role: .cancel) {}
        }
    }

    // MARK: مراسلة الشيخ

    private var sheikhCard: some View {
        Button { Task { await openSheikh() } } label: {
            HStack(spacing: 12) {
                Image(systemName: "shield")
                    .font(.app(size: 18))
                    .foregroundColor(p.gold600)
                    .frame(width: 44, height: 44)
                    .background(Circle().fill(p.gold500.opacity(0.15)))
                VStack(alignment: .leading, spacing: 2) {
                    Text("مراسلة الشيخ").font(.app(size: 15, weight: .semibold)).foregroundColor(p.b800)
                    Text("محادثة خاصة مع الشيخ للسؤال والمتابعة").font(.app(size: 12)).foregroundColor(p.b500)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                Text(sheikhBusy ? "..." : "فتح ›").font(.app(size: 12, weight: .semibold)).foregroundColor(p.gold600)
            }
            .padding(16)
            .card()
        }
        .buttonStyle(Pressable())
        .disabled(sheikhBusy)
    }

    // MARK: محادثاتي / الغرف

    private var segmented: some View {
        HStack(spacing: 4) {
            /* وعددُ ما لم يُقرأ وطلباتُ الانضمام المنتظرة بجانب كلٍّ منهما */
            let counts = [(repo.conversations ?? []).reduce(0) { $0 + $1.unread },
                          (repo.rooms ?? []).reduce(0) { $0 + $1.pendingCount }]
            ForEach(Array(["محادثاتي", "الغرف"].enumerated()), id: \.offset) { i, label in
                Button { tab = i } label: {
                    HStack(spacing: 6) {
                        Text(label)
                            .font(.app(size: 14, weight: .semibold))
                            .foregroundColor(tab == i ? p.b700 : p.b500)
                        if counts[i] > 0 {
                            Text("\(counts[i])").font(.app(size: 10, weight: .bold)).foregroundColor(.white)
                                .padding(.horizontal, 6).frame(minWidth: 18, minHeight: 18)
                                .background(Capsule().fill(i == 0 ? p.primary : p.gold600))
                        }
                    }
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 8)
                        .background(
                            RoundedRectangle(cornerRadius: 10)
                                .fill(tab == i ? p.surface : .clear)
                                .shadow(color: tab == i ? p.shadow : .clear, radius: 3, x: 0, y: 1)
                        )
                }
                .buttonStyle(.plain)
            }
        }
        .padding(4)
        .background(RoundedRectangle(cornerRadius: 12).fill(p.b50))
    }

    @ViewBuilder
    private var conversations: some View {
        if let all = repo.conversations {
            let list = all.sorted { ($0.lastAt ?? .distantPast) > ($1.lastAt ?? .distantPast) }
            VStack(spacing: 0) {
                ForEach(Array(list.enumerated()), id: \.element.id) { i, c in
                    if i > 0 { Rectangle().fill(p.b50).frame(height: 1) }
                    row(c)
                }
                if list.isEmpty {
                    Text("لا توجد محادثات بعد. ابدأ من صفحة الأعضاء.")
                        .font(.app(size: 13)).foregroundColor(p.b500)
                        .frame(maxWidth: .infinity).padding(32)
                }
            }
            .card()
        } else {
            EmptyCard(text: repo.chatError.isEmpty ? "جارٍ الجلب…" : "\(repo.chatError) — اسحب الشاشةَ للأسفل لتُعاد المحاولة")
        }
    }

    private func roomIcon(_ url: String, size: CGFloat) -> some View {
        Group {
            if url.isEmpty {
                Text("#").font(.app(size: size * 0.4, weight: .bold)).foregroundColor(p.gold600)
                    .frame(width: size, height: size)
                    .background(Circle().fill(p.sand100))
            } else {
                Avatar(url: url, size: size)
            }
        }
    }

    private func row(_ c: Conversation) -> some View {
        HStack(spacing: 0) {
            Button { shell.go("/chat/\(c.id)") } label: {
                HStack(spacing: 12) {
                    ZStack(alignment: .bottomLeading) {
                        if c.isRoom { roomIcon(c.face, size: 46) } else { Avatar(url: c.face, size: 46) }
                        if !c.isRoom && c.otherOnline {
                            Circle().fill(Color(hex: 0x10B981)).frame(width: 11, height: 11)
                                .overlay(Circle().stroke(p.surface, lineWidth: 2))
                        }
                    }
                    VStack(alignment: .leading, spacing: 3) {
                        HStack(alignment: .firstTextBaseline, spacing: 8) {
                            Text(c.name).font(.app(size: 14.5, weight: .semibold)).foregroundColor(p.b800).lineLimit(1)
                            Spacer(minLength: 0)
                            if let at = c.lastAt {
                                Text(Clock.ago(at)).font(.app(size: 10)).foregroundColor(p.b400)
                            }
                        }
                        Text(c.lastMessage.isEmpty ? "لا توجد رسائل بعد" : c.lastMessage)
                            .font(.app(size: 12)).foregroundColor(p.b500).lineLimit(1)
                    }
                    if c.unread > 0 {
                        Text("\(c.unread)").font(.app(size: 10, weight: .bold)).foregroundColor(.white)
                            .padding(.horizontal, 6).frame(minWidth: 20, minHeight: 20)
                            .background(Capsule().fill(p.primary))
                    }
                }
                .padding(16)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            Rectangle().fill(p.b50).frame(width: 1)
            VStack(spacing: 4) {
                Button(c.isRoom ? "مغادرة" : "إزالة") { leaving = c }
                    .font(.app(size: 10.5, weight: .semibold)).foregroundColor(p.b500)
                if isAdmin {
                    Button("حذف") { removing = (c.id, c.name, c.isRoom) }
                        .font(.app(size: 10.5, weight: .semibold)).foregroundColor(p.errFg)
                }
            }
            .padding(.horizontal, 10)
        }
    }

    @ViewBuilder
    private var rooms: some View {
        if let list = repo.rooms {
            VStack(spacing: 0) {
                ForEach(Array(list.enumerated()), id: \.element.id) { i, r in
                    if i > 0 { Rectangle().fill(p.b50).frame(height: 1) }
                    roomRow(r)
                }
                if list.isEmpty {
                    Text("لا توجد غرف بعد.").font(.app(size: 13)).foregroundColor(p.b500)
                        .frame(maxWidth: .infinity).padding(32)
                }
            }
            .card()
        } else {
            EmptyCard(text: repo.chatError.isEmpty ? "جارٍ الجلب…" : repo.chatError)
        }
    }

    private func roomRow(_ r: Room) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .top, spacing: 12) {
                roomIcon(r.avatar, size: 44)
                VStack(alignment: .leading, spacing: 4) {
                    Text(r.title.isEmpty ? "غرفة" : r.title).font(.app(size: 14.5, weight: .semibold)).foregroundColor(p.b800)
                        .fixedSize(horizontal: false, vertical: true)
                    HStack(spacing: 6) {
                        Text("\(r.membersCount) عضو").font(.app(size: 12, weight: .semibold)).foregroundColor(p.b600).underline()
                        if r.approval {
                            Text("بموافقة").font(.app(size: 10)).foregroundColor(p.b600)
                                .padding(.horizontal, 7).padding(.vertical, 1)
                                .background(Capsule().fill(p.sand100))
                        }
                        if r.isManager {
                            Text("أنت مدير").font(.app(size: 10)).foregroundColor(p.gold600)
                                .padding(.horizontal, 7).padding(.vertical, 1)
                                .background(Capsule().fill(p.gold500.opacity(0.15)))
                        }
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            HStack(spacing: 8) {
                if r.isMember {
                    PillButton(label: "دخول", primary: true) { shell.go("/chat/\(r.id)") }
                } else if r.requested {
                    Text("بانتظار الموافقة").font(.app(size: 11.5)).foregroundColor(p.b600)
                        .padding(.horizontal, 10).padding(.vertical, 5)
                        .background(Capsule().fill(p.sand100))
                } else {
                    PillButton(label: joining == r.id ? "…" : (r.approval ? "طلب الانضمام" : "انضمام"), primary: true) {
                        Task { await join(r) }
                    }
                }
                if r.isManager {
                    ZStack(alignment: .topLeading) {
                        PillButton(label: "إدارة") { shell.goWeb("/chat?tab=rooms") }
                        if r.pendingCount > 0 {
                            Text("\(r.pendingCount)").font(.app(size: 10, weight: .bold)).foregroundColor(.white)
                                .padding(.horizontal, 5).frame(minWidth: 18, minHeight: 18)
                                .background(Capsule().fill(p.gold600))
                                .offset(x: -6, y: -6)
                        }
                    }
                }
                Spacer(minLength: 0)
                if r.isManager {
                    Button("حذف") { removing = (r.id, r.title, true) }
                        .font(.app(size: 11, weight: .semibold)).foregroundColor(p.errFg)
                }
            }
        }
        .padding(16)
    }

    // MARK: الأفعال

    private func join(_ r: Room) async {
        guard joining.isEmpty else { return }
        joining = r.id
        defer { joining = "" }
        do {
            let res = try await Net.send("POST", "/api/chat/rooms", ["id": r.id])
            await repo.refreshChat()
            if res.bool("joined") { shell.go("/chat/\(r.id)") } else { note = "أُرسل طلبك، وسيصلك إشعارٌ حين يُقبل." }
        } catch {
            note = Net.message(error)
        }
    }

    private func leave(_ c: Conversation) async {
        do {
            _ = try await Net.send("DELETE", "/api/chat/\(c.id)?mode=leave")
            await repo.refreshChat()
        } catch {
            note = Net.message(error)
        }
    }

    private func remove(_ id: String) async {
        do {
            _ = try await Net.send("DELETE", "/api/chat/\(id)?mode=full")
            await repo.refreshChat()
        } catch {
            note = Net.message(error)
        }
    }

    private func openSheikh() async {
        sheikhBusy = true
        defer { sheikhBusy = false }
        do {
            let res = try await Net.send("POST", "/api/chat/dm", ["sheikh": true])
            let id = res.str("id")
            if !id.isEmpty { shell.go("/chat/\(id)") }
        } catch {
            note = Net.message(error)
        }
    }
}
