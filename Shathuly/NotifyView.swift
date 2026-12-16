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
            trailing: AnyView(Button("حسابي ←") { shell.go("/profile") }
                .font(.system(size: 12, weight: .semibold)).foregroundColor(p.b500)),
            refresh: { await load() }
        ) {
            if !loaded {
                EmptyCard(text: error.isEmpty ? "جارٍ الجلب…" : error)
            } else {
                Text("ثلاث خطوات: فعّل الإشعارات على جهازك، ثمّ اختر ما يصلك، ثمّ اضبط مواعيد تذكير الأوراد.")
                    .font(.system(size: 12)).foregroundColor(p.b500)
                    .fixedSize(horizontal: false, vertical: true)
                device
                what
                when
                FormNote(text: note, ok: noteOk)
                WideButton(label: busy == "save" ? "يُحفظ…" : "حفظ التنبيهات", busy: busy == "save") {
                    Task { await save() }
                }
                Text("لا يُحفظ شيءٌ حتّى تضغط «حفظ التنبيهات».")
                    .font(.system(size: 11.5)).foregroundColor(p.b400)
                    .frame(maxWidth: .infinity)
            }
        }
        .task { await load() }
    }

    // MARK: الأقسام

    private var device: some View {
        Panel(title: "١ — تفعيل الإشعارات على هذا الجهاز") {
            switch allowed {
            case .authorized, .provisional, .ephemeral:
                Text(Push.ready && devices > 0
                     ? "مأذونٌ لنا، ولك \(devicesText(devices)) مسجَّلٌ عند الملتقى."
                     : "مأذونٌ لنا بالإشعارات على هذا الجهاز، وتنبيهُ الصلاة يصلك منه.")
                    .font(.system(size: 13)).foregroundColor(p.b600)
                    .fixedSize(horizontal: false, vertical: true)
            case .denied:
                Text("نظامُ الجهاز يمنع إشعاراتِنا — ولا يصلك شيءٌ حتّى تأذن من الإعدادات.")
                    .font(.system(size: 13)).foregroundColor(p.errFg)
                    .fixedSize(horizontal: false, vertical: true)
                WideButton(label: "فتح إعدادات الجهاز", secondary: true) {
                    if let u = URL(string: UIApplication.openSettingsURLString) { UIApplication.shared.open(u) }
                }
            default:
                WideButton(label: "السماح بالإشعارات", secondary: true) {
                    Task {
                        await Push.register()
                        await readPermission()
                    }
                }
            }
            if Push.ready && (allowed == .authorized || allowed == .provisional) {
                WideButton(label: "إشعارٌ تجريبيّ الآن", busy: busy == "test", secondary: true) {
                    Task { await pushTest() }
                }
            }
        }
    }

    private var what: some View {
        Panel(title: "٢ — ما الذي يصلك؟", note: "اختر ما تحبّ أن يُنبّهك الملتقى إليه.") {
            toggle("رسائلُ المحادثات", "عند وصول رسالةٍ جديدةٍ إليك", $msgs)
            toggle("المجالسُ والأسئلة", "عند نشر مجلسٍ أو طرح سؤالٍ جديد", $majalis)
            toggle("المكتبة", "عند إضافة كتابٍ أو تسجيلٍ جديد", $library)
            toggle("تذكيرُ الأوراد", "في الوقت الذي تختاره أدناه", $awrad)
            Divider()
            MajalisRemind(always: true)
        }
    }

    private var when: some View {
        Panel(title: "٣ — مواعيدُ تذكير الأوراد",
              note: "يصلك التذكيرُ بما بقي من أورادك، ولا يصلك شيءٌ إن أتممتها.") {
            HStack {
                Text("المنطقة الزمنيّة").font(.system(size: 13)).foregroundColor(p.b700)
                Spacer()
                Menu {
                    Button("تحديدُها من الجهاز") { timezone = TimeZone.current.identifier }
                    ForEach(zones) { z in Button(z.label) { timezone = z.id } }
                } label: {
                    FilterChip(label: zoneLabel, on: false)
                }
            }
            Text("الوقتُ عندك الآن: \(Clock.clock(Clock.now(), tz: timezone))")
                .font(.system(size: 11.5)).foregroundColor(p.b500)
            timeRow("وقتُ التذكير على التطبيق", $pushTime)
                .opacity(awrad ? 1 : 0.5)
            Divider()
            toggle("تذكيرٌ عبر واتساب أيضاً", "", $waOn)
            if waOn {
                timeRow("وقتُ رسالة الواتساب", $waTime)
                VStack(alignment: .leading, spacing: 4) {
                    Text("رقمُ الواتساب").font(.system(size: 12)).foregroundColor(p.b500)
                    TextField("+90 5xx xxx xx xx", text: $waPhone)
                        .keyboardType(.phonePad)
                        .environment(\.layoutDirection, .leftToRight)
                        .font(.system(size: 14))
                        .padding(.horizontal, 12).padding(.vertical, 9)
                        .background(RoundedRectangle(cornerRadius: 12).fill(p.b50))
                    Text("بمفتاح دولته، هكذا: ‎+90 5xx xxx xx xx").font(.system(size: 11)).foregroundColor(p.b400)
                }
                WideButton(label: "تجربةُ رسالة واتساب", busy: busy == "wa", secondary: true) {
                    Task { await waTest() }
                }
            }
        }
    }

    private func toggle(_ title: String, _ sub: String, _ on: Binding<Bool>) -> some View {
        Toggle(isOn: on) {
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.system(size: 14, weight: .semibold)).foregroundColor(p.b800)
                if !sub.isEmpty { Text(sub).font(.system(size: 11.5)).foregroundColor(p.b500) }
            }
        }
        .tint(p.primary)
    }

    /// وقتٌ «HH:mm» يُختار بعجلة الساعة.
    private func timeRow(_ title: String, _ value: Binding<String>) -> some View {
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
            Text(title).font(.system(size: 13)).foregroundColor(p.b700)
            Spacer()
            DatePicker("", selection: date, displayedComponents: .hourAndMinute)
                .labelsHidden()
                .environment(\.locale, Locale(identifier: "en_GB"))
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
