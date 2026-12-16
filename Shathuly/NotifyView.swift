import SwiftUI
import UserNotifications

/// التنبيهاتُ أصليّةً — كـ`NotifyScreen.kt`: إذنُ الجهاز، وما يصلك، ومواعيدُ
/// تذكير الأوراد على التطبيق وعلى واتساب. ولا يُحفظ شيءٌ حتّى «حفظ التنبيهات»
/// (`/api/app/v1/notify`).
struct NotifyView: View {
    @EnvironmentObject private var shell: Shell
    @Environment(\.palette) private var p

    @State private var loaded = false
    @State private var error = ""
    @State private var msgs = true
    @State private var majalis = true
    @State private var library = true
    @State private var awrad = true
    @State private var pushTime = "20:00"
    @State private var timezone = "Europe/Istanbul"
    @State private var waOn = false
    @State private var waTime = "20:00"
    @State private var waPhone = ""
    @State private var devices = 0
    @State private var zones: [Zone] = []
    @State private var allowed: UNAuthorizationStatus = .notDetermined
    @State private var busy = ""
    @State private var note = ""
    @State private var noteOk = false

    var body: some View {
        SubPage(
            title: "التنبيهات",
            trailing: AnyView(PillButton(label: "حسابي ←") { shell.go("/profile") }),
            refresh: { await load() }
        ) {
            if !loaded {
                EmptyCard(text: error.isEmpty ? "جارٍ الجلب…" : error)
            } else {
                /* كالموقع: بطاقةٌ واحدةٌ فيها الخطواتُ الثلاث صناديقَ بحافّة، ثمّ زرُّ الحفظ تحتها */
                VStack(alignment: .leading, spacing: 14) {
                    Text("ثلاث خطوات: فعّل الإشعارات على جهازك، ثمّ اختر ما يصلك، ثمّ اضبط مواعيد تذكير الأوراد.")
                        .font(.app(size: 12)).foregroundColor(p.b500)
                        .fixedSize(horizontal: false, vertical: true)
                    device
                    what
                    when
                    Text("لا يُحفظ شيءٌ حتّى تضغط «حفظ التنبيهات» في أسفل الصفحة.")
                        .font(.app(size: 11)).foregroundColor(p.b400)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .padding(16)
                .frame(maxWidth: .infinity, alignment: .leading)
                .card()
                FormNote(text: note, ok: noteOk)
                WideButton(label: busy == "save" ? "يُحفظ…" : "حفظ التنبيهات", busy: busy == "save") {
                    Task { await save() }
                }
            }
        }
        .task { await load() }
    }

    // MARK: الأقسام

    /// صندوقُ خطوةٍ بحافّةٍ خفيفة — كأقسام صفحة الموقع.
    private func step<C: View>(_ title: String, _ note: String = "", @ViewBuilder _ content: () -> C) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(title).font(.display(size: 14.5, weight: .bold)).foregroundColor(p.b800)
            if !note.isEmpty {
                Text(note).font(.app(size: 11.5)).foregroundColor(p.b500)
                    .fixedSize(horizontal: false, vertical: true)
            }
            content()
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 16).stroke(p.b100, lineWidth: 1))
    }

    /// زرٌّ بحافّةٍ كأزرار الموقع الثانويّة.
    private func outline(_ label: String, busy: Bool = false, wide: Bool = false, _ tap: @escaping () -> Void) -> some View {
        Button(action: tap) {
            HStack(spacing: 6) {
                if busy { ProgressView().controlSize(.small) }
                Text(label).font(.app(size: 13, weight: .bold)).foregroundColor(p.b700)
            }
            .padding(.horizontal, 16).padding(.vertical, 10)
            .frame(maxWidth: wide ? .infinity : nil)
            .background(RoundedRectangle(cornerRadius: 12).fill(p.surface))
            .overlay(RoundedRectangle(cornerRadius: 12).stroke(p.b200, lineWidth: 1))
        }
        .buttonStyle(Pressable())
        .disabled(busy)
    }

    private func label(_ text: String) -> some View {
        Text(text).font(.app(size: 12.5, weight: .bold)).foregroundColor(p.b700)
    }

    private var device: some View {
        step("١ — تفعيل الإشعارات على هذا الجهاز", "تصلك الإشعارات حتّى والتطبيق مغلق. فعّلها مرّةً واحدةً على كلّ جهازٍ تستعمله.") {
            switch allowed {
            case .authorized, .provisional, .ephemeral:
                Text(Push.ready && devices > 0
                     ? "مأذونٌ لنا، ولك \(devicesText(devices)) مسجَّلٌ عند الملتقى."
                     : "مأذونٌ لنا بالإشعارات على هذا الجهاز، وتنبيهُ الصلاة يصلك منه.")
                    .font(.app(size: 12.5)).foregroundColor(p.b700)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(12)
                    .background(RoundedRectangle(cornerRadius: 12).fill(p.b50))
                    .fixedSize(horizontal: false, vertical: true)
            case .denied:
                Text("نظامُ الجهاز يمنع إشعاراتِنا — ولا يصلك شيءٌ حتّى تأذن بها من إعدادات الجهاز ثمّ تعود.")
                    .font(.app(size: 12.5)).foregroundColor(p.errFg)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(12)
                    .background(RoundedRectangle(cornerRadius: 12).fill(p.errBg))
                    .fixedSize(horizontal: false, vertical: true)
                outline("فتح إعدادات الجهاز", wide: true) {
                    if let u = URL(string: UIApplication.openSettingsURLString) { UIApplication.shared.open(u) }
                }
            default:
                outline("السماح بالإشعارات", wide: true) {
                    Task {
                        await Push.register()
                        await readPermission()
                    }
                }
            }
            if Push.ready && (allowed == .authorized || allowed == .provisional) {
                outline("إرسال إشعار تجريبي الآن", busy: busy == "test") { Task { await pushTest() } }
            }
        }
    }

    private var what: some View {
        step("٢ — ما الذي يصلك؟", "اختر ما تحبّ أن يُنبّهك الملتقى إليه.") {
            VStack(alignment: .leading, spacing: 14) {
                check("رسائلُ المحادثات", "عند وصول رسالةٍ جديدةٍ إليك", $msgs)
                check("المجالسُ والأسئلة", "عند نشر مجلسٍ أو طرح سؤالٍ جديد", $majalis)
                check("المكتبة", "عند إضافة كتابٍ أو تسجيلٍ جديد", $library)
                check("تذكيرُ الأوراد", "في الوقت الذي تختاره أدناه", $awrad)
            }
            MajalisRemind(always: true)
        }
    }

    private var when: some View {
        step("٣ — مواعيدُ تذكير الأوراد", "يصلك التذكيرُ بما بقي من أورادك، ولا يصلك شيءٌ إن أتممتها.") {
            label("المنطقة الزمنيّة")
            Menu {
                ForEach(zones) { z in Button(z.label) { timezone = z.id } }
            } label: { SelectBox(text: zoneLabel, wide: true) }
            outline("تحديد المنطقة تلقائياً") { timezone = TimeZone.current.identifier }
            Text("الوقتُ عندك الآن: \(Clock.clock(Clock.now(), tz: timezone))")
                .font(.app(size: 11)).foregroundColor(p.b400)
            Divider().padding(.vertical, 2)
            VStack(alignment: .leading, spacing: 6) {
                label("وقتُ التذكير على التطبيق")
                timeBox($pushTime)
            }
            .opacity(awrad ? 1 : 0.5)
            VStack(alignment: .leading, spacing: 12) {
                check("تذكيرٌ عبر واتساب أيضاً", "", $waOn)
                if waOn {
                    VStack(alignment: .leading, spacing: 6) {
                        label("وقتُ رسالة الواتساب")
                        timeBox($waTime)
                    }
                    VStack(alignment: .leading, spacing: 6) {
                        label("رقمُ الواتساب")
                        TextField("+90 5xx xxx xx xx", text: $waPhone)
                            .keyboardType(.phonePad)
                            .environment(\.layoutDirection, .leftToRight)
                            .font(.app(size: 14))
                            .padding(.horizontal, 12).padding(.vertical, 10)
                            .background(RoundedRectangle(cornerRadius: 12).fill(p.surface))
                            .overlay(RoundedRectangle(cornerRadius: 12).stroke(p.b200, lineWidth: 1))
                        Text("بمفتاح دولته، هكذا: \u{200E}+90 5xx xxx xx xx").font(.app(size: 11)).foregroundColor(p.b400)
                    }
                    outline("تجربة رسالة واتساب", busy: busy == "wa") { Task { await waTest() } }
                }
            }
            .padding(12)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(RoundedRectangle(cornerRadius: 14).stroke(p.b100, lineWidth: 1))
        }
    }

    /// خانةُ اختيارٍ كالموقع: المربّعُ في البداية، ثمّ العنوانُ وشرحُه.
    private func check(_ title: String, _ sub: String, _ on: Binding<Bool>) -> some View {
        Button { on.wrappedValue.toggle() } label: {
            HStack(alignment: .top, spacing: 10) {
                Image(systemName: on.wrappedValue ? "checkmark.square.fill" : "square")
                    .font(.app(size: 20))
                    .foregroundColor(on.wrappedValue ? p.primary : p.b300)
                VStack(alignment: .leading, spacing: 2) {
                    Text(title).font(.app(size: 14.5, weight: .bold)).foregroundColor(p.b800)
                    if !sub.isEmpty { Text(sub).font(.app(size: 11.5)).foregroundColor(p.b500) }
                }
                Spacer(minLength: 0)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    /// وقتٌ «HH:mm» في صندوقٍ كحقل الوقت في الموقع.
    private func timeBox(_ value: Binding<String>) -> some View {
        let date = Binding<Date>(
            get: {
                let parts = value.wrappedValue.split(separator: ":").compactMap { Int($0) }
                var c = DateComponents()
                c.hour = parts.first ?? 20
                c.minute = parts.count > 1 ? parts[1] : 0
                return Calendar.current.date(from: c) ?? Date()
            },
            set: { d in
                let c = Calendar.current.dateComponents([.hour, .minute], from: d)
                value.wrappedValue = String(format: "%02d:%02d", c.hour ?? 20, c.minute ?? 0)
            }
        )
        return HStack {
            DatePicker("", selection: date, displayedComponents: .hourAndMinute)
                .labelsHidden()
                .environment(\.locale, Locale(identifier: "en_GB"))
            Spacer(minLength: 0)
        }
    }

    private var zoneLabel: String {
        zones.first { $0.id == timezone }?.label ?? timezone
    }

    private func devicesText(_ n: Int) -> String {
        switch n {
        case 1: return "جهازٌ واحد"
        case 2: return "جهازان"
        case 3...10: return "\(n) أجهزة"
        default: return "\(n) جهازاً"
        }
    }

    // MARK: النداءات

    private func readPermission() async {
        allowed = await UNUserNotificationCenter.current().notificationSettings().authorizationStatus
    }

    private func load() async {
        await readPermission()
        if Demo.on {
            timezone = "Europe/Istanbul"
            zones = [Zone(id: "Europe/Istanbul", label: "تركيا — إسطنبول")]
            loaded = true
            return
        }
        do {
            let o = try await Net.get("/api/app/v1/notify")
            msgs = o.bool("push_messages", true)
            majalis = o.bool("push_majalis", true)
            library = o.bool("push_library", true)
            awrad = o.bool("push_awrad", true)
            pushTime = o.str("push_time").isEmpty ? "20:00" : o.str("push_time")
            timezone = o.str("timezone").isEmpty ? TimeZone.current.identifier : o.str("timezone")
            waOn = o.bool("wa_enabled")
            waTime = o.str("wa_time").isEmpty ? "20:00" : o.str("wa_time")
            waPhone = o.str("wa_phone")
            devices = o.int("devices")
            loaded = true
            error = ""
        } catch {
            if !loaded { self.error = Net.message(error) }
        }
        if zones.isEmpty, let pr = try? await Net.get("/api/app/v1/prayer") {
            zones = pr.arr("timezones").map { Zone(id: $0.str("id"), label: $0.str("label")) }
        }
    }

    private func save() async {
        busy = "save"
        note = ""
        defer { busy = "" }
        do {
            _ = try await Net.send("PATCH", "/api/app/v1/notify", [
                "push_messages": msgs, "push_majalis": majalis, "push_library": library,
                "push_awrad": awrad, "push_time": pushTime, "timezone": timezone,
                "wa_enabled": waOn, "wa_time": waTime, "wa_phone": waPhone,
            ])
            note = "حُفظت إعداداتُ التنبيهات."
            noteOk = true
        } catch {
            note = Net.message(error)
            noteOk = false
        }
    }

    private func pushTest() async {
        busy = "test"
        defer { busy = "" }
        do {
            let o = try await Net.send("POST", "/api/me/push-test")
            note = "أُرسل إشعارٌ تجريبيٌّ إلى \(devicesText(o.int("devices")))."
            noteOk = true
        } catch {
            note = Net.message(error)
            noteOk = false
        }
    }

    private func waTest() async {
        busy = "wa"
        defer { busy = "" }
        do {
            _ = try await Net.send("POST", "/api/me/whatsapp-test")
            note = "أُرسلت رسالةٌ تجريبيّةٌ إلى رقمك على الواتساب."
            noteOk = true
        } catch {
            note = Net.message(error)
            noteOk = false
        }
    }
}

/// منطقةٌ زمنيّة باسمها العربيّ — من قوائم `/api/app/v1/prayer`.
struct Zone: Identifiable, Hashable {
    let id: String
    let label: String
}
