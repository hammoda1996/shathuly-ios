import AVFoundation
import SwiftUI
import UIKit

// MARK: - النموذج — كـ`Message` في الموقع

struct ChatMsg: Identifiable, Equatable {
    let id: String
    let senderId: String
    let senderName: String
    let senderAvatar: String
    var content: String
    let createdAt: String
    let date: Date?
    var edited: Bool
    var deleted: Bool
    let replyTo: String
    let replySender: String
    let replyContent: String
    let replyDeleted: Bool
    let kind: String
    let audioUrl: String
    let audioMs: Int
    let imageUrl: String

    static func parse(_ o: JSON) -> ChatMsg {
        ChatMsg(
            id: o.str("id"), senderId: o.str("sender_id"), senderName: o.str("sender_name"),
            senderAvatar: o.str("sender_avatar"), content: o.str("content"), createdAt: o.str("created_at"),
            date: Clock.parse(o.str("created_at")), edited: !o.str("edited_at").isEmpty,
            deleted: !o.str("deleted_at").isEmpty, replyTo: o.str("reply_to"),
            replySender: o.str("reply_sender_id"), replyContent: o.str("reply_content"),
            replyDeleted: o.bool("reply_deleted"), kind: o.str("kind").isEmpty ? "text" : o.str("kind"),
            audioUrl: o.str("audio_url"), audioMs: o.int("audio_ms"), imageUrl: o.str("image_url")
        )
    }
}

struct ChatPerson {
    let id: String
    let name: String
    let avatar: String
    let place: String
    let online: Bool
    let isAdmin: Bool
}

/// معرّفُ صاحب الجلسة — يُحفظ مع جلسته، فإن تغيّرت الجلسةُ سُئل الخادمُ من جديد.
enum Me {
    static func id() async -> String {
        let cookie = await Api.cookie() ?? ""
        let d = UserDefaults.standard
        if !cookie.isEmpty, d.string(forKey: "me.cookie") == cookie, let id = d.string(forKey: "me.id"), !id.isEmpty {
            return id
        }
        guard let o = try? await Net.get("/api/me"), let u = o.obj("user") else { return "" }
        d.set(cookie, forKey: "me.cookie")
        d.set(u.str("id"), forKey: "me.id")
        return u.str("id")
    }
}

/// مهلةُ تعديل الرسالة وحذفها — ربعُ ساعة، والخادمُ يحكم بها أيضاً.
private let editWindow: TimeInterval = 15 * 60

// MARK: - حالُ المحادثة: الجلبُ والبثُّ اللحظيّ والأفعال

@MainActor
final class ThreadModel: ObservableObject {
    let id: String
    @Published var messages: [ChatMsg] = []
    @Published var people: [String: ChatPerson] = [:]
    @Published var isRoom = false
    @Published var title = "محادثة"
    @Published var avatar = ""
    @Published var subtitle = ""
    @Published var otherId = ""
    @Published var delivered: Date?
    @Published var read: Date?
    @Published var pinned: ChatMsg?
    @Published var canPin = false
    @Published var blockedByMe = false
    @Published var blockedMe = false
    @Published var loaded = false
    @Published var error = ""
    var me = ""
    private var blockedIds = Set<String>()
    private var lastAt = ""
    private var since = ""
    private var live: Task<Void, Never>?
    private var poll: Task<Void, Never>?

    init(id: String) { self.id = id }

    func load() async {
        if Demo.on {
            me = "me"
            apply(Demo.thread(), full: true)
            loaded = true
            return
        }
        if me.isEmpty { me = await Me.id() }
        do {
            let o = try await Net.get("/api/chat/\(id)")
            apply(o, full: true)
            loaded = true
            error = ""
        } catch {
            if !loaded { self.error = Net.message(error) }
        }
    }

    private func apply(_ o: JSON, full: Bool) {
        if full {
            var map: [String: ChatPerson] = [:]
            for m in o.arr("members") {
                map[m.str("id")] = ChatPerson(
                    id: m.str("id"), name: m.str("full_name"), avatar: m.str("avatar_url"),
                    place: [m.str("city"), m.str("country")].filter { !$0.isEmpty }.joined(separator: "، "),
                    online: m.bool("online"), isAdmin: m.bool("is_admin")
                )
            }
            people = map
            let conv = o.obj("conversation") ?? [:]
            isRoom = conv.str("type") == "room"
            if isRoom {
                otherId = ""
                title = conv.str("title").isEmpty ? "غرفة" : conv.str("title")
                avatar = conv.str("avatar_url")
                subtitle = "\(map.count) عضو"
            } else {
                let other = map.values.first { $0.id != me }
                otherId = other?.id ?? ""
                title = other?.name ?? "عضو"
                avatar = other?.avatar ?? ""
                subtitle = other.map { $0.online ? "حاضرٌ الآن" : $0.place } ?? ""
            }
            canPin = o.bool("can_pin")
            blockedIds = Set(o.strings("blocked_ids"))
            if let b = o.obj("block") {
                blockedByMe = b.bool("mine")
                blockedMe = b.bool("theirs")
            }
            messages = o.arr("messages").map(ChatMsg.parse).filter { !blockedIds.contains($0.senderId) }
        } else {
            for m in o.arr("messages").map(ChatMsg.parse) { add(m) }
            for m in o.arr("changed").map(ChatMsg.parse) { replace(m) }
        }
        lastAt = messages.last?.createdAt ?? lastAt
        if !o.str("server_time").isEmpty { since = o.str("server_time") }
        if let r = o.obj("receipts") { mergeReceipts(r) }
        if o["pinned"] != nil {
            pinned = o.obj("pinned").map(ChatMsg.parse)
        }
    }

    func add(_ m: ChatMsg) {
        if blockedIds.contains(m.senderId) { return }
        if messages.contains(where: { $0.id == m.id }) { return }
        messages.append(m)
        if m.createdAt > lastAt { lastAt = m.createdAt }
    }

    func replace(_ m: ChatMsg) {
        if let i = messages.firstIndex(where: { $0.id == m.id }) { messages[i] = m }
    }

    private func mergeReceipts(_ r: JSON) {
        if let d = Clock.parse(r.str("delivered_at")), d > (delivered ?? .distantPast) { delivered = d }
        if let d = Clock.parse(r.str("read_at")), d > (read ?? .distantPast) { read = d }
    }

    // MARK: البثّ

    func start() {
        stop()
        if Demo.on { return }
        live = Task { [weak self] in await self?.stream() }
        poll = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(nanoseconds: 12_000_000_000)
                await self?.refresh()
            }
        }
    }

    func stop() {
        live?.cancel()
        poll?.cancel()
        live = nil
        poll = nil
    }

    private func refresh() async {
        var q: [String] = []
        let enc: (String) -> String = { $0.addingPercentEncoding(withAllowedCharacters: .alphanumerics) ?? $0 }
        if !lastAt.isEmpty { q.append("after=" + enc(lastAt)) }
        if !since.isEmpty { q.append("since=" + enc(since)) }
        guard !q.isEmpty, let o = try? await Net.get("/api/chat/\(id)?" + q.joined(separator: "&")) else { return }
        apply(o, full: false)
    }

    private func stream() async {
        while !Task.isCancelled {
            if let url = URL(string: Site.origin + "/api/chat/\(id)/stream") {
                var req = URLRequest(url: url)
                req.timeoutInterval = 3600
                req.setValue("text/event-stream", forHTTPHeaderField: "Accept")
                if let c = await Api.cookie() { req.setValue(c, forHTTPHeaderField: "Cookie") }
                do {
                    let (bytes, resp) = try await URLSession.shared.bytes(for: req)
                    if (resp as? HTTPURLResponse)?.statusCode == 200 {
                        var event = "message"
                        for try await line in bytes.lines {
                            if Task.isCancelled { return }
                            if line.hasPrefix("event:") {
                                event = line.dropFirst(6).trimmingCharacters(in: .whitespaces)
                            } else if line.hasPrefix("data:") {
                                let data = line.dropFirst(5).trimmingCharacters(in: .whitespaces)
                                handle(event, data)
                                event = "message"
                            }
                        }
                    }
                } catch {}
            }
            try? await Task.sleep(nanoseconds: 4_000_000_000)
        }
    }

    private func handle(_ event: String, _ data: String) {
        guard let d = data.data(using: .utf8),
              let o = (try? JSONSerialization.jsonObject(with: d)) as? JSON else { return }
        switch event {
        case "message":
            let m = ChatMsg.parse(o)
            add(m)
            if m.senderId != me { markRead() }
        case "update":
            replace(ChatMsg.parse(o))
        case "receipt":
            if o.str("user_id") != me { mergeReceipts(o) }
        default:
            break
        }
    }

    func markRead() {
        let cid = self.id
        Task { _ = try? await Net.send("POST", "/api/chat/\(cid)/read") }
    }

    // MARK: الأفعال — وكلٌّ يُرجع رسالةَ الخطأ أو لا شيء

    func send(_ text: String, replyTo: String?) async -> String? {
        var body: JSON = ["content": text]
        if let replyTo { body["reply_to"] = replyTo }
        do {
            let o = try await Net.send("POST", "/api/chat/\(id)", body)
            if let m = o.obj("message") { add(ChatMsg.parse(m)) }
            return nil
        } catch {
            return Net.message(error)
        }
    }

    func edit(_ m: ChatMsg, _ text: String) async -> String? {
        do {
            let o = try await Net.send("PATCH", "/api/chat/\(id)/messages/\(m.id)", ["content": text])
            if let x = o.obj("message") { replace(ChatMsg.parse(x)) }
            return nil
        } catch {
            return Net.message(error)
        }
    }

    func delete(_ m: ChatMsg) async -> String? {
        do {
            let o = try await Net.send("DELETE", "/api/chat/\(id)/messages/\(m.id)")
            if let x = o.obj("message") { replace(ChatMsg.parse(x)) }
            return nil
        } catch {
            return Net.message(error)
        }
    }

    func pin(_ m: ChatMsg?) async -> String? {
        do {
            if let m {
                _ = try await Net.send("POST", "/api/chat/\(id)/pin", ["message_id": m.id])
            } else {
                _ = try await Net.send("DELETE", "/api/chat/\(id)/pin")
            }
            pinned = m
            return nil
        } catch {
            return Net.message(error)
        }
    }

    func report(_ m: ChatMsg, reason: String) async -> String {
        do {
            let o = try await Net.send("POST", "/api/chat/\(id)/messages/\(m.id)/report", ["reason": reason])
            return o.bool("again") ? "سبق أن أبلغتَ عن هذه الرسالة" : "وصل بلاغك إلى المشرفين — جزاك الله خيراً"
        } catch {
            return Net.message(error)
        }
    }

    func block(_ userId: String) async -> String {
        do {
            _ = try await Net.send("POST", "/api/me/blocks", ["user_id": userId])
            blockedIds.insert(userId)
            if userId == otherId {
                blockedByMe = true
            } else {
                messages.removeAll { $0.senderId == userId }
            }
            return "حُظر \(people[userId]?.name ?? "العضو")"
        } catch {
            return Net.message(error)
        }
    }

    func unblock() async -> String {
        do {
            _ = try await Net.send("DELETE", "/api/me/blocks?user_id=\(otherId)")
            blockedIds.remove(otherId)
            blockedByMe = false
            return "أُلغي الحظر"
        } catch {
            return Net.message(error)
        }
    }

    func name(_ id: String) -> String {
        if id == me { return "أنت" }
        return people[id]?.name ?? "عضو"
    }
}

// MARK: - الشاشة

/// داخلُ المحادثة أصليّاً — كـ`ChatScreen.kt`: الرسائلُ تصل لحظةَ إرسالها، والردُّ
/// والنسخُ والتعديلُ والحذفُ والتثبيت، والإبلاغُ والحظر (2.118)، وعلاماتُ الوصول
/// والقراءة. وإرسالُ الصوت والصور (للمشرفين) من صفحة الموقع.
struct ChatView: View {
    @EnvironmentObject private var shell: Shell
    @EnvironmentObject private var repo: Repo
    @Environment(\.palette) private var p
    @Environment(\.scenePhase) private var phase
    @StateObject private var model: ThreadModel

    @State private var text = ""
    @State private var replyTo: ChatMsg?
    @State private var editing: ChatMsg?
    @State private var sending = false
    @State private var note = ""
    @State private var menuFor: ChatMsg?
    @State private var reportFor: ChatMsg?
    @State private var reason = ""
    @State private var blockFor: String?
    @State private var deleteFor: ChatMsg?
    @State private var shown: Shown?
    @FocusState private var typing: Bool

    @MainActor
    init(conversationId: String) {
        _model = StateObject(wrappedValue: ThreadModel(id: conversationId))
    }

    private var isAdmin: Bool { shell.isAdmin || repo.snap?.isAdmin == true }

    var body: some View {
        VStack(spacing: 0) {
            header
            if let pin = model.pinned, !pin.deleted { pinBar(pin) }
            if !model.loaded {
                Spacer()
                Text(model.error.isEmpty ? "جارٍ الجلب…" : model.error)
                    .font(.app(size: 13)).foregroundColor(p.b500)
                Spacer()
            } else {
                list
            }
            if !note.isEmpty {
                Text(note).font(.app(size: 12)).foregroundColor(p.b600)
                    .frame(maxWidth: .infinity).padding(.vertical, 6).background(p.b50)
            }
            composer
        }
        .background(p.bg.ignoresSafeArea())
        .task {
            await model.load()
            model.markRead()
            model.start()
        }
        .onDisappear { model.stop() }
        .onChange(of: phase) { now in
            if now == .active { Task { await model.load() }; model.start() } else { model.stop() }
        }
        .sheet(item: $shown) { s in ImageViewer(url: s.url) }
        .confirmationDialog("الرسالة", isPresented: Binding(get: { menuFor != nil }, set: { if !$0 { menuFor = nil } }), presenting: menuFor) { m in
            actions(m)
        }
        .alert("الإبلاغ عن الرسالة", isPresented: Binding(get: { reportFor != nil }, set: { if !$0 { reportFor = nil } })) {
            TextField("السبب (اختياريّ)", text: $reason)
            Button("إبلاغ") {
                if let m = reportFor {
                    Task {
                        note = await model.report(m, reason: reason)
                        reason = ""
                        let sender = m.senderId
                        if !(model.people[sender]?.isAdmin ?? false) && sender != model.me { blockFor = sender }
                    }
                }
            }
            Button("إلغاء", role: .cancel) { reason = "" }
        } message: {
            Text("يصل البلاغ إلى المشرفين فينظرون في الرسالة.")
        }
        .confirmationDialog("حظر \(blockFor.map { model.name($0) } ?? "")؟", isPresented: Binding(get: { blockFor != nil }, set: { if !$0 { blockFor = nil } }), titleVisibility: .visible) {
            Button("حظر", role: .destructive) {
                if let u = blockFor { Task { note = await model.block(u) } }
            }
            Button("إلغاء", role: .cancel) {}
        } message: {
            Text("لا ترى رسائله في الغرف، ولا يراسلك ولا تراسله. وتُلغيه متى شئت من «حسابي».")
        }
        .confirmationDialog("حذف هذه الرسالة؟", isPresented: Binding(get: { deleteFor != nil }, set: { if !$0 { deleteFor = nil } }), titleVisibility: .visible) {
            Button("حذف", role: .destructive) {
                if let m = deleteFor { Task { if let e = await model.delete(m) { note = e } } }
            }
            Button("إلغاء", role: .cancel) {}
        }
    }

    // MARK: الرأس

    private var header: some View {
        HStack(spacing: 10) {
            Button { shell.go("/chat") } label: {
                Image(systemName: "chevron.right")
                    .font(.app(size: 17, weight: .semibold)).foregroundColor(p.b500)
                    .frame(width: 34, height: 34)
            }
            .accessibilityLabel("رجوع")
            Button {
                if !model.otherId.isEmpty { shell.go("/members/\(model.otherId)") }
            } label: {
                HStack(spacing: 10) {
                    if model.isRoom && model.avatar.isEmpty {
                        /* كالموقع: الغرفةُ بلا صورةٍ «#» على رمليّ */
                        Text("#").font(.app(size: 15, weight: .bold)).foregroundColor(p.gold600)
                            .frame(width: 38, height: 38)
                            .background(Circle().fill(p.sand100))
                    } else {
                        Avatar(url: model.avatar, size: 38)
                    }
                    VStack(alignment: .leading, spacing: 1) {
                        Text(model.title).font(.display(size: 15, weight: .bold)).foregroundColor(p.b800).lineLimit(1)
                        if !model.subtitle.isEmpty {
                            Text(model.subtitle).font(.app(size: 11))
                                .foregroundColor(model.subtitle == "حاضرٌ الآن" ? Color(hex: 0x10B981) : p.b500)
                                .lineLimit(1)
                        }
                    }
                }
            }
            .buttonStyle(.plain)
            Spacer(minLength: 0)
            Menu {
                if !model.otherId.isEmpty && !(model.people[model.otherId]?.isAdmin ?? false) && !model.blockedByMe {
                    Button(role: .destructive) { blockFor = model.otherId } label: { Label("حظر هذا العضو", systemImage: "nosign") }
                }
                if isAdmin {
                    Button { shell.goWeb("/chat/\(model.id)") } label: { Label("إرسال صورةٍ أو صوت (صفحة الموقع)", systemImage: "photo") }
                }
                Button { Task { await model.load() } } label: { Label("تحديث", systemImage: "arrow.clockwise") }
            } label: {
                Image(systemName: "ellipsis.circle").font(.app(size: 20)).foregroundColor(p.b500)
                    .frame(width: 36, height: 36)
                    .tapArea(4)
            }
            .accessibilityLabel("خيارات المحادثة")
        }
        .padding(.horizontal, 10).padding(.vertical, 8)
        .background(p.surface)
        .overlay(alignment: .bottom) { Rectangle().fill(p.b100).frame(height: 0.5) }
    }

    private func pinBar(_ m: ChatMsg) -> some View {
        HStack(spacing: 8) {
            Image(systemName: "pin.fill").font(.app(size: 12)).foregroundColor(p.gold600)
            VStack(alignment: .leading, spacing: 1) {
                Text("رسالة مثبّتة · \(model.name(m.senderId))").font(.app(size: 11, weight: .bold)).foregroundColor(p.gold600)
                Text(m.content).font(.app(size: 12)).foregroundColor(p.b700).lineLimit(1)
            }
            Spacer(minLength: 0)
            if model.canPin {
                Button { Task { if let e = await model.pin(nil) { note = e } } } label: {
                    Image(systemName: "xmark").font(.app(size: 12, weight: .bold)).foregroundColor(p.b400)
                        .frame(width: 30, height: 30)
                        .tapArea(7)
                }
                .accessibilityLabel("إلغاء التثبيت")
            }
        }
        .padding(.horizontal, 12).padding(.vertical, 8)
        .background(p.gold500.opacity(0.12))
    }

    // MARK: الرسائل

    private var list: some View {
        ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(spacing: 6) {
                    Text(model.isRoom
                         ? "الغرف العامة للذكر والعلم والشعر، وتُفحص الرسائل قبل نشرها. واضغط رسالةً مسيئةً للإبلاغ عنها أو حظر كاتبها."
                         : "المحادثات الخاصة تُفحص رسائلها أيضاً حفظاً لأدب الملتقى. اضغط رسالةً للرد عليها أو نسخها أو الإبلاغ عنها.")
                        .font(.app(size: 11)).foregroundColor(p.b500)
                        .multilineTextAlignment(.center)
                        .padding(10)
                        .background(RoundedRectangle(cornerRadius: 12).fill(p.surface.opacity(0.8)))
                        .padding(.bottom, 6)
                    ForEach(Array(model.messages.enumerated()), id: \.element.id) { i, m in
                        let prev = i > 0 ? model.messages[i - 1] : nil
                        if dayOf(m) != prev.map(dayOf) {
                            Text(dayLabel(m)).font(.app(size: 10.5)).foregroundColor(p.b500)
                                .padding(.horizontal, 12).padding(.vertical, 4)
                                .background(Capsule().fill(p.surface))
                                .padding(.vertical, 6)
                        }
                        bubble(m).id(m.id)
                    }
                    if model.messages.isEmpty {
                        Text("لا توجد رسائل بعد — ابدأ بالسلام.").font(.app(size: 13)).foregroundColor(p.b400)
                            .padding(.vertical, 40)
                    }
                    Color.clear.frame(height: 1).id("end")
                }
                .padding(.horizontal, 10).padding(.vertical, 12)
                .frame(maxWidth: 760)
                .frame(maxWidth: .infinity)
            }
            .scrollDismissesKeyboard(.interactively)
            .onAppear { proxy.scrollTo("end", anchor: .bottom) }
            .onChange(of: model.messages.count) { _ in
                withAnimation(.easeOut(duration: 0.2)) { proxy.scrollTo("end", anchor: .bottom) }
            }
            .onChange(of: typing) { on in
                if on { DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { proxy.scrollTo("end", anchor: .bottom) } }
            }
        }
    }

    private func dayOf(_ m: ChatMsg) -> String {
        guard let d = m.date else { return "" }
        let f = DateFormatter()
        f.calendar = Calendar(identifier: .gregorian)
        f.dateFormat = "yyyy-MM-dd"
        return f.string(from: d)
    }

    private func dayLabel(_ m: ChatMsg) -> String {
        let d = dayOf(m)
        return d.isEmpty ? "" : Clock.pretty(d)
    }

    private func bubble(_ m: ChatMsg) -> some View {
        let mine = m.senderId == model.me
        let person = model.people[m.senderId]
        return HStack(alignment: .bottom, spacing: 6) {
            if mine { Spacer(minLength: 40) }
            if !mine {
                Button { shell.go("/members/\(m.senderId)") } label: {
                    Avatar(url: person?.avatar ?? m.senderAvatar, size: 28)
                }
                .buttonStyle(.plain)
            }
            VStack(alignment: .leading, spacing: 3) {
                if !mine && model.isRoom {
                    Text(person?.name ?? (m.senderName.isEmpty ? "عضو" : m.senderName))
                        .font(.app(size: 10.5, weight: .bold)).foregroundColor(p.b500)
                }
                if !m.replyTo.isEmpty && !m.deleted {
                    VStack(alignment: .leading, spacing: 1) {
                        Text(model.name(m.replySender)).font(.app(size: 10.5, weight: .bold))
                            .foregroundColor(mine ? .white : p.primary)
                        Text(m.replyDeleted ? "حُذفت هذه الرسالة" : m.replyContent)
                            .font(.app(size: 11.5)).lineLimit(2)
                            .foregroundColor(mine ? .white.opacity(0.85) : p.b600)
                    }
                    .padding(.horizontal, 8).padding(.vertical, 5)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(RoundedRectangle(cornerRadius: 8).fill(mine ? Color.white.opacity(0.15) : p.b50))
                }
                if m.deleted {
                    Text("حُذفت هذه الرسالة").italic().font(.app(size: 13))
                        .foregroundColor(mine ? .white.opacity(0.8) : p.b400)
                } else if m.kind == "image", let u = absURL(m.imageUrl) {
                    Button { shown = Shown(url: u) } label: {
                        AsyncImage(url: u) { img in img.resizable().scaledToFit() } placeholder: {
                            p.b100.frame(height: 160)
                        }
                        .frame(maxWidth: 240, maxHeight: 300)
                        .clipShape(RoundedRectangle(cornerRadius: 10))
                    }
                    .buttonStyle(.plain)
                    if !m.content.isEmpty && !m.content.contains("🖼") { messageText(m, mine) }
                } else if m.kind == "voice" {
                    VoiceNote(url: m.audioUrl, ms: m.audioMs, mine: mine)
                } else {
                    messageText(m, mine)
                }
                HStack(spacing: 4) {
                    if m.edited && !m.deleted { Text("معدّلة") }
                    Text(m.date.map { Clock.clock($0, tz: TimeZone.current.identifier) } ?? "")
                    if mine && !model.isRoom { tick(m) }
                }
                .font(.app(size: 9.5))
                .foregroundColor(mine ? .white.opacity(0.75) : p.b400)
            }
            .padding(.horizontal, 12).padding(.vertical, 8)
            .background(
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .fill(mine ? p.primary : p.surface)
                    .shadow(color: p.shadow, radius: 2, x: 0, y: 1)
            )
            .frame(maxWidth: 520, alignment: mine ? .trailing : .leading)
            .onTapGesture { if !m.deleted { menuFor = m } }
            if !mine { Spacer(minLength: 40) }
        }
        .environment(\.layoutDirection, .rightToLeft)
    }

    private func messageText(_ m: ChatMsg, _ mine: Bool) -> some View {
        Text(m.content)
            .font(.app(size: 14.5))
            .foregroundColor(mine ? .white : p.b800)
            .fixedSize(horizontal: false, vertical: true)
            .multilineTextAlignment(.leading)
    }

    private func tick(_ m: ChatMsg) -> some View {
        let at = m.date ?? .distantFuture
        let readIt = (model.read ?? .distantPast) >= at
        let got = readIt || (model.delivered ?? .distantPast) >= at
        return Text(got ? "✓✓" : "✓").fontWeight(.bold)
            .foregroundColor(readIt ? Color(hex: 0x6EE7B7) : .white.opacity(0.7))
    }

    @ViewBuilder
    private func actions(_ m: ChatMsg) -> some View {
        let mine = m.senderId == model.me
        let fresh = Date().timeIntervalSince(m.date ?? .distantPast) < editWindow
        Button("رد") {
            replyTo = m
            editing = nil
            typing = true
        }
        if m.kind == "text" || (m.kind == "image" && !m.content.contains("🖼")) {
            Button("نسخ") {
                UIPasteboard.general.string = m.content
                flash("نُسخت الرسالة")
            }
        }
        if mine && fresh && m.kind != "voice" {
            Button("تعديل") {
                editing = m
                replyTo = nil
                text = m.content
                typing = true
            }
        }
        if model.canPin {
            Button(model.pinned?.id == m.id ? "إلغاء التثبيت" : "تثبيت") {
                Task { if let e = await model.pin(model.pinned?.id == m.id ? nil : m) { note = e } }
            }
        }
        if (mine && fresh) || isAdmin {
            Button("حذف", role: .destructive) { deleteFor = m }
        }
        if !mine {
            Button("إبلاغ عن الرسالة", role: .destructive) { reportFor = m }
            if !(model.people[m.senderId]?.isAdmin ?? false) && !(m.senderId == model.otherId && model.blockedByMe) {
                Button("حظر الكاتب", role: .destructive) { blockFor = m.senderId }
            }
        }
        Button("إلغاء", role: .cancel) {}
    }

    // MARK: صندوق الكتابة

    @ViewBuilder
    private var composer: some View {
        if !model.isRoom && (model.blockedByMe || model.blockedMe) {
            HStack(spacing: 10) {
                Text(model.blockedByMe ? "حظرتَ هذا العضو، فلا تراسله ولا يراسلك." : "لا يمكنك مراسلة هذا العضو.")
                    .font(.app(size: 12.5)).foregroundColor(p.b600)
                if model.blockedByMe {
                    PillButton(label: "إلغاء الحظر") { Task { note = await model.unblock() } }
                }
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 14)
            .background(p.surface)
        } else {
            VStack(spacing: 0) {
                if let r = replyTo ?? editing {
                    HStack(spacing: 8) {
                        Rectangle().fill(p.primary).frame(width: 3)
                        VStack(alignment: .leading, spacing: 1) {
                            Text(editing != nil ? "تعديل رسالتك" : "الرد على \(model.name(r.senderId))")
                                .font(.app(size: 11, weight: .bold)).foregroundColor(p.primary)
                            Text(r.content).font(.app(size: 12)).foregroundColor(p.b600).lineLimit(1)
                        }
                        Spacer()
                        Button {
                            if editing != nil { text = "" }
                            replyTo = nil
                            editing = nil
                        } label: {
                            Image(systemName: "xmark").foregroundColor(p.b400)
                                .frame(width: 30, height: 30)
                                .tapArea(7)
                        }
                        .accessibilityLabel(editing != nil ? "إلغاء التعديل" : "إلغاء الردّ")
                    }
                    .padding(.horizontal, 12).padding(.vertical, 6)
                    .background(p.b50)
                }
                HStack(alignment: .bottom, spacing: 8) {
                    TextField("اكتب رسالتك...", text: $text, axis: .vertical)
                        .lineLimit(1...5)
                        .focused($typing)
                        .font(.app(size: 15))
                        .padding(.horizontal, 12).padding(.vertical, 9)
                        .background(RoundedRectangle(cornerRadius: 18).fill(p.b50))
                    Button { Task { await submit() } } label: {
                        Image(systemName: editing != nil ? "checkmark" : "paperplane.fill")
                            .font(.app(size: 16, weight: .semibold))
                            .foregroundColor(.white)
                            .rotationEffect(.degrees(editing != nil ? 0 : 180))
                            .frame(width: 40, height: 40)
                            .background(Circle().fill(p.primary.opacity(canSend ? 1 : 0.4)))
                            .tapArea(2)
                    }
                    .disabled(!canSend)
                    .accessibilityLabel(editing != nil ? "حفظ التعديل" : "إرسال")
                }
                .padding(.horizontal, 10).padding(.vertical, 8)
            }
            .background(p.surface)
            .overlay(alignment: .top) { Rectangle().fill(p.b100).frame(height: 0.5) }
        }
    }

    private var canSend: Bool {
        !sending && !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    private func submit() async {
        let body = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !body.isEmpty else { return }
        sending = true
        defer { sending = false }
        if let e = editing {
            if let err = await model.edit(e, body) {
                note = err
            } else {
                editing = nil
                text = ""
            }
            return
        }
        let reply = replyTo?.id
        text = ""
        replyTo = nil
        if let err = await model.send(body, replyTo: reply) {
            note = err
            text = body
        } else {
            note = ""
        }
    }

    private func flash(_ s: String) {
        note = s
        DispatchQueue.main.asyncAfter(deadline: .now() + 2) { if note == s { note = "" } }
    }
}

/// رسالةٌ صوتيّة — تُسمع في مكانها.
struct VoiceNote: View {
    @Environment(\.palette) private var p
    let url: String
    let ms: Int
    let mine: Bool
    @State private var player: AVPlayer?
    @State private var playing = false

    var body: some View {
        Button {
            if playing {
                player?.pause()
                playing = false
            } else {
                Task {
                    if player == nil, let u = absURL(url) {
                        try? AVAudioSession.sharedInstance().setCategory(.playback)
                        var options: [String: Any] = [:]
                        if let c = await Api.cookie() { options["AVURLAssetHTTPHeaderFieldsKey"] = ["Cookie": c] }
                        player = AVPlayer(playerItem: AVPlayerItem(asset: AVURLAsset(url: u, options: options)))
                    }
                    await player?.seek(to: .zero)
                    player?.play()
                    playing = true
                    let secs = Double(max(ms, 1000)) / 1000
                    try? await Task.sleep(nanoseconds: UInt64(secs * 1_000_000_000))
                    playing = false
                }
            }
        } label: {
            HStack(spacing: 8) {
                Image(systemName: playing ? "pause.fill" : "play.fill")
                Text("🎤 " + Audio.clock(Double(ms) / 1000))
                    .font(.app(size: 13, weight: .semibold))
            }
            .foregroundColor(mine ? .white : p.primary)
            .padding(.vertical, 4)
        }
        .buttonStyle(.plain)
    }
}
