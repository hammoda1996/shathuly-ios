import SwiftUI

/// أوقاتُ الصلاة أصليّةً — كـ`PrayerScreen.kt` في أصلها: مواقيتُ اليوم والعدُّ إلى التالية،
/// ومواقيتُ الأيّام القادمة، وتنبيهُ الأذان (أيُّ الصلوات، وقبلها بكم، وبأيّ صوت) يُحفظ في الخادم
/// ويُجدوَل في الجهاز. وتغييرُ المدينة وطريقة الحساب في صفحة الموقع.
struct PrayerView: View {
    @EnvironmentObject private var repo: Repo
    @EnvironmentObject private var shell: Shell
    @Environment(\.palette) private var p

    @State private var days: [PrayerDay] = []
    @State private var place = ""
    @State private var tz = ""
    @State private var notify = ""
    @State private var sound = "adhan"
    @State private var before = 0
    @State private var loading = true
    @State private var saving = false
    @State private var error = ""

    private let letters = Array("fdami")
    private let names = ["الفجر", "الظهر", "العصر", "المغرب", "العشاء"]

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("أوقات الصلاة").font(.system(size: 21, weight: .bold)).foregroundColor(p.b800)
                        if !place.isEmpty { Text(place).font(.system(size: 12)).foregroundColor(p.b500) }
                    }
                    Spacer()
                    PillButton(label: "المدينة والحساب") { shell.goWeb("/prayer") }
                }

                if let s = repo.snap, let today = days.first ?? s.prayersToday() {
                    PrayersCard(s: s, day: today)
                } else if loading {
                    EmptyCard(text: "جارٍ الجلب…")
                }
                if !error.isEmpty { Notice(text: error, bg: p.errBg, fg: p.errFg) }

                notifyCard
                if days.count > 1 { upcoming }
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 16)
            .frame(maxWidth: 720)
            .frame(maxWidth: .infinity)
        }
        .background(p.bg.ignoresSafeArea())
        .refreshable { await load() }
        .task { await load() }
    }

    // MARK: التنبيه

    private var notifyCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("تنبيهُ الأذان").font(.system(size: 15, weight: .bold)).foregroundColor(p.b800)
            Text(notify.isEmpty ? "التنبيهُ مطفأ — اختر الصلوات التي تريد أن يُؤذَّن لها."
                 : "التنبيهُ مُشعَلٌ على \(notify.count) من الصلوات الخمس، ويعمل بلا شبكة.")
                .font(.system(size: 12)).foregroundColor(p.b500)
            HStack(spacing: 6) {
                ForEach(0..<5, id: \.self) { i in
                    let on = notify.contains(letters[i])
                    Button {
                        toggle(i)
                    } label: {
                        Text(names[i])
                            .font(.system(size: 12, weight: .bold))
                            .foregroundColor(on ? .white : p.b600)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 9)
                            .background(RoundedRectangle(cornerRadius: 12).fill(on ? p.primary : p.b50))
                    }
                    .buttonStyle(Pressable())
                }
            }
            HStack {
                Text("قبل الأذان").font(.system(size: 13)).foregroundColor(p.b700)
                Spacer()
                Picker("قبل الأذان", selection: Binding(get: { before }, set: { before = $0; Task { await save() } })) {
                    Text("عند دخول الوقت").tag(0)
                    ForEach([5, 10, 15, 20, 30, 45, 60], id: \.self) { m in Text("قبله بـ\(m) دقيقة").tag(m) }
                }
                .pickerStyle(.menu)
                .tint(p.b700)
            }
            HStack {
                Text("الصوت").font(.system(size: 13)).foregroundColor(p.b700)
                Spacer()
                Picker("الصوت", selection: Binding(get: { sound }, set: { sound = $0; Task { await save() } })) {
                    Text("أذانُ الملتقى").tag("adhan")
                    Text("نغمةُ التنبيه المعتادة").tag("beep")
                    Text("بلا صوت").tag("silent")
                }
                .pickerStyle(.menu)
                .tint(p.b700)
            }
            if sound == "adhan" {
                Text("آبل لا تسمح لصوت الإشعار بأكثر من ثلاثين ثانية — فيُسمع أوّلُ الأذان.")
                    .font(.system(size: 11)).foregroundColor(p.b400)
            }
            if saving {
                Text("جارٍ الحفظ…").font(.system(size: 11)).foregroundColor(p.b400)
            }
        }
        .padding(18)
        .card()
    }

    private func toggle(_ i: Int) {
        let l = letters[i]
        var set = Set(notify)
        if set.contains(l) { set.remove(l) } else { set.insert(l) }
        notify = String(letters.filter { set.contains($0) })
        Task { await save() }
    }

    // MARK: الأيّام القادمة

    private var upcoming: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text("الأيّام القادمة").font(.system(size: 15, weight: .bold)).foregroundColor(p.b800).padding(.bottom, 8)
            HStack {
                Text("اليوم").frame(width: 78, alignment: .leading)
                ForEach(names, id: \.self) { Text($0).frame(maxWidth: .infinity) }
            }
            .font(.system(size: 10.5, weight: .semibold)).foregroundColor(p.b400)
            .padding(.bottom, 6)
            ForEach(Array(days.dropFirst().prefix(9).enumerated()), id: \.offset) { _, d in
                Rectangle().fill(p.b50).frame(height: 1)
                HStack {
                    Text(dayLabel(d.date)).frame(width: 78, alignment: .leading)
                        .font(.system(size: 11, weight: .semibold)).foregroundColor(p.b700)
                    ForEach(Array(d.five.enumerated()), id: \.offset) { _, x in
                        Text(x.1.map { Clock.clock($0, tz: tz) } ?? "—")
                            .font(.system(size: 11)).foregroundColor(p.b600)
                            .lineLimit(1).minimumScaleFactor(0.7)
                            .frame(maxWidth: .infinity)
                    }
                }
                .padding(.vertical, 8)
            }
        }
        .padding(18)
        .card()
    }

    private func dayLabel(_ date: String) -> String {
        guard let (_, m, d) = Clock.parts(date) else { return date }
        let w = Clock.weekday(date)
        return "\((0...6).contains(w) ? Clock.arDays[w] : "") \(d)/\(m)"
    }

    // MARK: الشبكة

    private func apply(_ o: JSON) {
        let st = o.obj("settings") ?? [:]
        days = o.arr("days").map { p in
            PrayerDay(
                date: p.str("date"),
                fajr: Clock.parse(p.str("fajr")), sunrise: Clock.parse(p.str("sunrise")),
                dhuhr: Clock.parse(p.str("dhuhr")), asr: Clock.parse(p.str("asr")),
                maghrib: Clock.parse(p.str("maghrib")), isha: Clock.parse(p.str("isha")),
                estimated: p.bool("estimated")
            )
        }
        place = o.str("place")
        tz = st.str("timezone").isEmpty ? (repo.snap?.tz ?? "") : st.str("timezone")
        notify = st.str("notify")
        sound = st.str("sound").isEmpty ? "adhan" : st.str("sound")
        before = st.int("before")
    }

    private func load() async {
        if Demo.on {
            loading = false
            days = repo.snap?.prayers ?? []
            place = repo.snap?.place ?? ""
            tz = repo.snap?.tz ?? ""
            notify = "fdami"
            return
        }
        if let data = UserDefaults.standard.data(forKey: "prayer.doc"),
           let o = (try? JSONSerialization.jsonObject(with: data)) as? JSON, days.isEmpty {
            apply(o)
        }
        let cookie = await Api.cookie()
        do {
            let o = try await Api.call("GET", "/api/app/v1/prayer", cookie: cookie)
            apply(o)
            error = ""
            if let data = try? JSONSerialization.data(withJSONObject: o) {
                UserDefaults.standard.set(data, forKey: "prayer.doc")
            }
        } catch {
            if days.isEmpty { self.error = (error as? ApiError)?.message ?? "لا اتّصال" }
        }
        loading = false
    }

    private func save() async {
        if Demo.on { return }
        saving = true
        defer { saving = false }
        let cookie = await Api.cookie()
        do {
            let o = try await Api.call("POST", "/api/app/v1/prayer",
                                       body: ["notify": notify, "sound": sound, "before": before], cookie: cookie)
            apply(o)
            error = ""
            if let data = try? JSONSerialization.data(withJSONObject: o) {
                UserDefaults.standard.set(data, forKey: "prayer.doc")
            }
            /* تُعاد مواعيدُ الأذان في الجهاز بالإعداد الجديد */
            await Prayers.reschedule(repo.snap)
        } catch {
            self.error = (error as? ApiError)?.message ?? "تعذّر الحفظ — تحقّق من الاتّصال"
        }
    }
}
