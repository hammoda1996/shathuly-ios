import PhotosUI
import SwiftUI

/// إدارةُ الغرفة لمديريها — كـ`RoomManage.kt`: الصورةُ والاسمُ والدخولُ بموافقة، والطلباتُ والأعضاءُ والمديرون.
struct RoomManageSheet: View {
    @EnvironmentObject private var repo: Repo
    @Environment(\.palette) private var p
    let room: Room
    @State private var title = ""
    @State private var avatar = ""
    @State private var saved = ""
    @State private var approval = false
    @State private var people: [RoomPerson] = []
    @State private var asks: [RoomPerson] = []
    @State private var sheikh = ""
    @State private var me = ""
    @State private var loaded = false
    @State private var busy = ""
    @State private var failed = ""
    @State private var photo: PhotosPickerItem?
    @State private var picking: Picking?
    @State private var kick: RoomPerson?

    private enum Picking: String, Identifiable {
        case member, manager
        var id: String { rawValue }
    }

    private var path: String { "/api/chat/rooms/\(room.id)" }

    var body: some View {
        SheetBox(title: "إدارة «\(saved.isEmpty ? (room.title.isEmpty ? "غرفة" : room.title) : saved)»") {
            if !failed.isEmpty {
                Text(failed).font(.app(size: 13)).foregroundColor(p.errFg).padding(12).lead()
                    .background(RoundedRectangle(cornerRadius: 12).fill(p.errBg)).padding(.bottom, 8)
            }
            if !loaded {
                if failed.isEmpty { Spinner(size: 26, color: p.b500).frame(maxWidth: .infinity).padding(.vertical, 30) }
            } else {
                Text("\(arNum(people.count)) عضواً").font(.app(size: 12)).foregroundColor(p.b600)
                Group { picture; naming; entry; requests }
                Group { adding; managers; members }
            }
        }
        .task {
            me = await Me.id()
            await load()
        }
        .onChange(of: photo) { x in
            guard let x else { return }
            photo = nil
            run("avatar") {
                guard let d = try await x.loadTransferable(type: Data.self), let img = UIImage(data: d), let jpg = Pic.square(img, side: 512) else {
                    throw ApiError(code: 0, message: "تعذّرت قراءةُ الصورة")
                }
                _ = try await Net.upload(path + "/avatar", data: jpg, filename: "room.jpg", mime: "image/jpeg")
            }
        }
        .sheet(item: $picking) { k in
            let ids = Set(people.map(\.id)), heads = Set(people.filter(\.manager).map(\.id))
            SheetBox(title: k == .member ? "إضافة عضو" : "تعيين مدير") {
                PeoplePicker(hide: k == .member ? ids : heads, only: { k == .member || $0.sup },
                             empty: k == .member ? "لا أحد بهذا الاسم." : "لا أحدَ غيرُهم — المديرُ مشرفٌ أو مسؤولُ المذاكرات",
                             tail: { _ in EmptyView() }) { m in
                    picking = nil
                    if k == .member {
                        run("add") { _ = try await Net.send("PATCH", path, ["add_members": [m.id]]) }
                    } else {
                        run("managers") { _ = try await Net.send("PATCH", path, ["managers": Array(heads) + [m.id]]) }
                    }
                }
            }
            .environment(\.palette, p)
        }
        .confirmationDialog("إخراج «\(kick?.name ?? "")» من الغرفة؟", isPresented: Binding(get: { kick != nil }, set: { if !$0 { kick = nil } }), titleVisibility: .visible) {
            Button("إخراج", role: .destructive) {
                if let m = kick { run("kick") { _ = try await Net.send("DELETE", path + "?user_id=\(m.id)") } }
            }
            Button("إلغاء", role: .cancel) {}
        }
    }

    private func head(_ t: String, _ n: Int = 0) -> some View {
        HStack(spacing: 6) {
            Text(t).font(.app(size: 14, weight: .bold)).foregroundColor(p.b700)
            if n > 0 {
                Text(arNum(n)).font(.app(size: 11, weight: .bold)).foregroundColor(p.gold600).padding(.horizontal, 7).padding(.vertical, 1)
                    .background(Capsule().fill(p.gold500.opacity(0.15)))
            }
        }
        .padding(.top, 18).padding(.bottom, 8)
    }

    private func hint(_ t: String) -> some View { Text(t).font(.app(size: 12)).foregroundColor(p.b500).padding(.top, 6) }

    private func quiet(_ t: String) -> some View {
        Text(t).font(.app(size: 13)).foregroundColor(p.b600).padding(12).lead().background(RoundedRectangle(cornerRadius: 12).fill(p.b50))
    }

    private var picture: some View {
        VStack(alignment: .leading, spacing: 0) {
            head("صورة الغرفة")
            HStack(spacing: 12) {
                RoomFace(url: avatar, size: 56)
                PhotosPicker(selection: $photo, matching: .images) {
                    Text(busy == "avatar" ? "…" : avatar.isEmpty ? "اختر صورة" : "تغيير الصورة").font(.app(size: 13, weight: .bold)).foregroundColor(p.b700)
                        .padding(.horizontal, 14).frame(height: 40).background(RoundedRectangle(cornerRadius: 12).fill(p.b50))
                }
                .disabled(!busy.isEmpty)
                if !avatar.isEmpty {
                    SolidButton(label: "إزالة", main: false, size: 13, height: 40) { run("avatar") { _ = try await Net.send("DELETE", path + "/avatar") } }
                }
            }
            hint("وإن لم توضع صورة ظهر رمز #.")
        }
    }

    private var naming: some View {
        VStack(alignment: .leading, spacing: 0) {
            head("اسم الغرفة")
            HStack(spacing: 8) {
                Field(hint: "اسم الغرفة", text: $title, max: 80)
                SolidButton(label: "حفظ", height: 48, busy: busy == "name") {
                    let t = title.trimmingCharacters(in: .whitespaces)
                    if t.count < 2 { failed = "اسم الغرفة قصيرٌ جدّاً"; return }
                    if t != saved { run("name") { _ = try await Net.send("PATCH", path, ["title": t]) } }
                }
            }
        }
    }

    private var entry: some View {
        VStack(alignment: .leading, spacing: 0) {
            head("الدخول إلى الغرفة")
            Toggle(isOn: Binding(get: { approval }, set: { on in
                approval = on
                run("approval") { _ = try await Net.send("PATCH", path, ["approval": on]) }
            })) {
                Text("لا يدخلها أحد إلّا بموافقة مديرها").font(.app(size: 14)).foregroundColor(p.b700)
            }
            .tint(p.fill600).disabled(!busy.isEmpty)
            if !approval { hint("الغرفة مفتوحة الآن — ينضمّ إليها من شاء.") }
        }
    }

    private var requests: some View {
        VStack(alignment: .leading, spacing: 0) {
            head("طلبات الدخول", asks.count)
            if asks.isEmpty { quiet("لا طلبات معلّقة.") }
            ForEach(asks) { r in
                HStack(spacing: 8) {
                    Face(name: r.name, url: r.avatar, size: 32)
                    Text(r.name).font(.app(size: 14)).foregroundColor(p.b800).lineLimit(1).lead()
                    SolidButton(label: "قبول", size: 12, height: 34) { decide(r, "approve") }
                    word("رفض") { decide(r, "reject") }
                }
                .padding(.vertical, 6).disabled(!busy.isEmpty)
            }
        }
    }

    private func decide(_ r: RoomPerson, _ act: String) {
        run("req") { _ = try await Net.send("POST", path, ["user_id": r.id, "action": act]) }
    }

    private func word(_ t: String, _ tap: @escaping () -> Void) -> some View {
        Button(action: tap) { Text(t).font(.app(size: 13, weight: .bold)).foregroundColor(p.errFg).padding(.horizontal, 10).frame(height: 34).tapArea(5) }
            .buttonStyle(Pressable())
    }

    private var adding: some View {
        VStack(alignment: .leading, spacing: 0) {
            head("إضافة أعضاء")
            OutlineButton(label: busy == "add" ? "…" : "إضافة عضو", height: 44) { picking = .member }.disabled(!busy.isEmpty)
            hint("من تضمّه يدخل الغرفة مباشرةً بلا طلبٍ منه، ويصله إشعار.")
        }
    }

    private var managers: some View {
        let heads = people.filter(\.manager)
        return VStack(alignment: .leading, spacing: 0) {
            head("مديرو الغرفة")
            if heads.isEmpty { quiet("لا مدير لهذه الغرفة.") }
            ForEach(heads) { m in
                HStack(spacing: 8) {
                    Face(name: m.name, url: m.avatar, size: 32)
                    Text(m.name).font(.app(size: 14)).foregroundColor(p.b800).lineLimit(1).lead()
                    word("عزل") { run("managers") { _ = try await Net.send("PATCH", path, ["managers": heads.map(\.id).filter { $0 != m.id }]) } }
                }
                .padding(.vertical, 6).disabled(!busy.isEmpty)
            }
            OutlineButton(label: busy == "managers" ? "…" : "تعيين مدير", height: 44) { picking = .manager }.disabled(!busy.isEmpty).padding(.top, 8)
            hint("ولا يُعيَّن مديراً إلا من كان مشرفاً على الملتقى.")
        }
    }

    private var members: some View {
        LazyVStack(alignment: .leading, spacing: 0) {
            head("الأعضاء")
            ForEach(people) { m in
                HStack(spacing: 8) {
                    Face(name: m.name, url: m.avatar, size: 32)
                    Text(m.name).font(.app(size: 14)).foregroundColor(p.b800).lineLimit(1).lead()
                    if m.manager { ManagerTag() } else if m.id != me && m.id != sheikh { word("إخراج") { kick = m } }
                }
                .padding(.vertical, 6).disabled(!busy.isEmpty)
            }
        }
    }

    private func load() async {
        do {
            let o = try await Net.get(path)
            let r = o.obj("room") ?? [:]
            saved = r.str("title")
            title = saved
            avatar = r.str("avatar_url")
            approval = r.bool("approval")
            people = RoomPerson.parse(o.arr("members"))
            asks = RoomPerson.parse(o.arr("requests"))
            sheikh = o.str("sheikh_id")
            loaded = true
            failed = ""
        } catch { failed = Net.message(error) }
    }

    private func run(_ key: String, _ act: @escaping () async throws -> Void) {
        guard busy.isEmpty else { return }
        busy = key
        Task {
            do {
                try await act()
                await load()
                await repo.refreshChat()
            } catch {
                await load()
                failed = Net.message(error)
            }
            busy = ""
        }
    }
}
