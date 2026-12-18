import SwiftUI

/// خيارٌ من قوائم الخادم (طريقةُ الحساب والصوت): معرّفٌ واسمٌ وشرح.
struct PickOpt: Identifiable, Hashable {
    let id: String
    let label: String
    let note: String
}

/// «إعدادات الصلاة» أصليّةً — على صورة صفحة الموقع (`/prayer`): أوقاتُ اليوم، ثمّ «على أيّ بلدٍ
/// تُحسب؟» (الدولةُ والمدينةُ والمنطقةُ وطريقةُ الحساب ومذهبُ العصر)، ثمّ التنبيهُ عند دخول الوقت،
/// ثمّ ضبطُ المواقيت — ويُحفظ ذلك كلُّه بزرٍّ واحد (`/api/app/v1/prayer`)، ثمّ تُجدوَل الأذاناتُ في الجهاز.
struct PrayerView: View {
    @EnvironmentObject private var repo: Repo
    @EnvironmentObject private var shell: Shell
    @Environment(\.palette) private var p

    @State private var days: [PrayerDay] = []
    @State private var place = ""
    @State private var loaded = false
    @State private var saving = false
    @State private var note = ""
    @State private var noteOk = false

    @State private var country = ""
    @State private var city = ""
    @State private var tz = ""
    @State private var method = ""
    @State private var asr = ""
    @State private var notify = ""
    @State private var sound = "adhan"
    @State private var before = 0
    @State private var adjust = [0, 0, 0, 0, 0]

    @State private var countries: [String] = []
    @State private var cities: [String: [String]] = [:]
    @State private var zones: [Zone] = []
    @State private var methods: [PickOpt] = []
    @State private var sounds: [PickOpt] = []
    @State private var beforeMax = 60
    @State private var adjustMax = 30
    @State private var soundTitle = ""
    @State private var fajrTitle = ""

    private let letters = Array("fdami")
    private let names = ["الفجر", "الظهر", "العصر", "المغرب", "العشاء"]

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                HStack(alignment: .firstTextBaseline) {
                    Text("إعدادات الصلاة").font(.display(size: 20, weight: .bold)).foregroundColor(p.b800)
                    Spacer()
                    Button("الرئيسية ←") { shell.go("/dashboard") }
                        .font(.app(size: 12, weight: .semibold)).foregroundColor(p.b500)
                }
                todayCard
                if !loaded {
                    EmptyCard(text: note.isEmpty ? "جارٍ الجلب…" : note)
                } else {
                    placeCard
                    notifyCard
                    adjustCard
                    FormNote(text: note, ok: noteOk)
                    HStack(spacing: 10) {
                        WideButton(label: saving ? "يُحفظ…" : "حفظ إعدادات الصلاة", busy: saving) { Task { await save() } }
                        Button { shell.go("/notifications") } label: {
                            Text("بقيّةُ التنبيهات").font(.app(size: 13.5, weight: .bold)).foregroundColor(p.b700)
                                .padding(.horizontal, 16).padding(.vertical, 12)
                                .background(RoundedRectangle(cornerRadius: 14).stroke(p.b200, lineWidth: 1))
                        }
                        .buttonStyle(Pressable())
                    }
                }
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

    // MARK: أوقاتُ اليوم

    private var todayCard: some View {
        let day = days.first ?? repo.snap?.prayersToday()
        let zone = tz.isEmpty ? (repo.snap?.tz ?? "Europe/Istanbul") : tz
        let rows: [(String, Date?, Bool)] = day.map { d in
            [("الفجر", d.fajr, false), ("الشروق", d.sunrise, true), ("الظهر", d.dhuhr, false),
             ("العصر", d.asr, false), ("المغرب", d.maghrib, false), ("العشاء", d.isha, false)]
        } ?? []
        return VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("أوقاتُ اليوم").font(.display(size: 15, weight: .bold)).foregroundColor(p.b800)
                Spacer()
                Text(place.isEmpty ? (repo.snap?.place ?? "") : place).font(.app(size: 11)).foregroundColor(p.b400)
            }
            if rows.isEmpty {
                Text("حدّد مدينتك أدناه لتظهر أوقاتُ الصلاة.").font(.app(size: 12)).foregroundColor(p.b500)
            } else {
                HStack(spacing: 2) {
                    ForEach(Array(rows.enumerated()), id: \.offset) { _, r in
                        VStack(spacing: 3) {
                            Text(r.0).font(.app(size: 10.5)).foregroundColor(r.2 ? p.b300 : p.b400)
                            Text(r.1.map { Clock.clock($0, tz: zone) } ?? "—")
                                .font(.app(size: 11.5, weight: .bold)).foregroundColor(r.2 ? p.b400 : p.b600)
                                .lineLimit(1).minimumScaleFactor(0.7)
                        }
                        .frame(maxWidth: .infinity)
                    }
                }
                if repo.snap?.nextPrayer(Clock.now()) != nil {
                    Rectangle().fill(p.b50).frame(height: 1)
                    /* الصلاةُ التالية تُعاد مع كلّ ثانية — فإذا دخل وقتُها انتقل العدُّ إلى التي بعدها */
                    TimelineView(.periodic(from: .now, by: 1)) { _ in
                        if let next = repo.snap?.nextPrayer(Clock.now()) {
                            HStack {
                                Text("\(next.0) بعد").font(.app(size: 11)).foregroundColor(p.b400)
                                Spacer()
                                Text(Clock.countdown(next.1.timeIntervalSince(Clock.now())))
                                    .font(.display(size: 14, weight: .bold)).foregroundColor(p.b800)
                                    .monospacedDigit()
                            }
                        }
                    }
                }
            }
        }
        .padding(16)
        .card()
    }

    // MARK: على أيّ بلدٍ تُحسب؟

    private var placeCard: some View {
        let cityList = cities[country] ?? []
        let m = methods.first { $0.id == method }
        return VStack(alignment: .leading, spacing: 14) {
            Text("على أيّ بلدٍ تُحسب؟").font(.display(size: 16, weight: .bold)).foregroundColor(p.b800)
            labeled("الدولة") {
                Menu {
                    ForEach(countries, id: \.self) { c in Button(c) { country = c; city = "" } }
                } label: { SelectBox(text: country.isEmpty ? "اختر الدولة" : country, wide: true) }
            }
            labeled("المدينة") {
                if cityList.isEmpty {
                    InputBox(hint: country.isEmpty ? "اختر الدولة أوّلاً" : "اسم المدينة", text: $city)
                } else {
                    Menu {
                        ForEach(cityList, id: \.self) { c in Button(c) { city = c } }
                    } label: { SelectBox(text: city.isEmpty ? "اختر المدينة" : city, wide: true) }
                }
            }
            labeled("المنطقة الزمنيّة") {
                HStack(spacing: 8) {
                    Menu {
                        ForEach(zones) { z in Button(z.label) { tz = z.id } }
                    } label: { SelectBox(text: zones.first { $0.id == tz }?.label ?? tz, wide: true) }
                    Button { tz = TimeZone.current.identifier } label: {
                        Text("من جهازي").font(.app(size: 13, weight: .bold)).foregroundColor(p.b700)
                            .padding(.horizontal, 14).padding(.vertical, 9)
                            .background(RoundedRectangle(cornerRadius: 12).stroke(p.b200, lineWidth: 1))
                    }
                    .buttonStyle(Pressable())
                }
            }
            hint("بها يُعرف «اليوم» عندك، وبها تُكتب الأوقات. وهي غيرُ المدينة: تركيا كلُّها منطقةٌ واحدة، وبين فجر إسطنبول وفجر ماردين نصفُ ساعة.")
            Rectangle().fill(p.b50).frame(height: 1)
            labeled("طريقةُ الحساب") {
                Menu {
                    ForEach(methods) { o in Button(o.label) { method = o.id } }
                } label: { SelectBox(text: m?.label ?? "اختر الطريقة", wide: true) }
            }
            if let m, !m.note.isEmpty { hint(m.note) }
            hint("وإن خالف وقتُك مسجدَك فهذا أوّلُ ما تُصلحه — قبل «ضبط المواقيت» أدناه. فالطريقةُ تُصلح الفجرَ والعشاءَ جملةً، والضبطُ إنّما هو لدقيقةٍ أو دقيقتين بعدها.")
            labeled("وقتُ العصر — على أيّ مذهب؟") {
                Menu {
                    Button("الجمهور — إذا صار ظلُّ الشيء مثلَه") { asr = "" }
                    Button("الحنفيّة — إذا صار ظلُّ الشيء مثليه") { asr = "hanafi" }
                } label: {
                    SelectBox(text: asr == "hanafi" ? "الحنفيّة — إذا صار ظلُّ الشيء مثليه" : "الجمهور — إذا صار ظلُّ الشيء مثلَه", wide: true)
                }
            }
        }
        .padding(18)
        .card()
    }

    // MARK: التنبيهُ عند دخول الوقت

    private var notifyCard: some View {
        let s = sounds.first { $0.id == sound }
        return VStack(alignment: .leading, spacing: 14) {
            Text("التنبيهُ عند دخول الوقت").font(.display(size: 16, weight: .bold)).foregroundColor(p.b800)
            hint("يُرفع الأذانُ في تطبيق الملتقى على هاتفك، ويعمل بلا شبكة — فالمواقيتُ محفوظةٌ فيه لعشرة أيّام.")
            Text(notify.isEmpty ? "التنبيهُ مُطفأٌ — ولن يُؤذَّن لك حتّى تختار الصلوات أدناه." : "التنبيهُ مُشعَلٌ على \(notify.count) من الصلوات الخمس.")
                .font(.app(size: 12, weight: .semibold)).foregroundColor(notify.isEmpty ? p.b500 : p.b700)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, 14).padding(.vertical, 10)
                .background(RoundedRectangle(cornerRadius: 12).fill(p.b50.opacity(notify.isEmpty ? 0.6 : 1)))
            LazyVGrid(columns: [GridItem(.flexible(), spacing: 10), GridItem(.flexible(), spacing: 10)], spacing: 10) {
                ForEach(0..<5, id: \.self) { i in
                    let on = notify.contains(letters[i])
                    /* كالموقع: المختارةُ بحافّةٍ خضراء وخلفيّةٍ فاتحة، وغيرُها بحافّةٍ باهتة */
                    Button { toggle(i) } label: {
                        Text(names[i])
                            .font(.app(size: 14, weight: .semibold))
                            .foregroundColor(on ? p.b800 : p.b400)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 10)
                            .background(RoundedRectangle(cornerRadius: 12).fill(on ? p.b50 : Color.clear))
                            .overlay(RoundedRectangle(cornerRadius: 12).stroke(on ? p.b500 : p.b200, lineWidth: 1))
                    }
                    .buttonStyle(Pressable())
                }
            }
            labeled("قبل الأذان بـ") {
                Menu {
                    Button("عند الأذان") { before = 0 }
                    ForEach([5, 10, 15, 20, 30, 45, 60].filter { $0 <= beforeMax }, id: \.self) { m in
                        Button("\(m) دقيقة") { before = m }
                    }
                } label: { SelectBox(text: before == 0 ? "عند الأذان" : "\(before) دقيقة", wide: true) }
            }
            labeled("الصوت") {
                Menu {
                    ForEach(sounds) { o in Button(o.label) { sound = o.id } }
                } label: { SelectBox(text: s?.label ?? "أذانُ الملتقى", wide: true) }
            }
            if let s, !s.note.isEmpty { hint(s.note) }
            if sound.hasPrefix("adhan") {
                VStack(alignment: .leading, spacing: 4) {
                    Text(adhanText).font(.app(size: 12)).foregroundColor(p.b600)
                        .fixedSize(horizontal: false, vertical: true)
                    Text("وآبل لا تسمح لصوت الإشعار في الآيفون بأكثر من ثلاثين ثانية — فيُسمع أوّلُ الأذان.")
                        .font(.app(size: 11)).foregroundColor(p.b400)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(12)
                .background(RoundedRectangle(cornerRadius: 12).fill(p.b50))
            }
        }
        .padding(18)
        .card()
    }

    private var adhanText: String {
        let a = soundTitle.isEmpty ? "الأذان" : soundTitle
        let f = fajrTitle.isEmpty ? a : fajrTitle
        return "يُرفع لك \(a)، وفي الفجر \(f). وقد اختاره الإشرافُ للملتقى، ويُنزَّل في هاتفك مرّةً واحدةً فيعمل بلا شبكة."
    }

    // MARK: ضبطُ المواقيت

    private var adjustCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("ضبطُ المواقيت").font(.display(size: 16, weight: .bold)).foregroundColor(p.b800)
            hint("حسابُنا فلكيٌّ على طريقة رابطة العالم الإسلاميّ. والمساجدُ تختلف عنها بدقائق: بلدٌ يؤذّن للعشاء على خمسَ عشرةَ درجةً وحسابُنا على سبعَ عشرة. فمن أراد أن يوافق تنبيهُه مسجدَه قدّم أو أخّر هنا — وأكثرُه \(adjustMax) دقيقة.")
            ForEach(0..<5, id: \.self) { i in
                HStack(spacing: 10) {
                    Text(names[i]).font(.app(size: 14, weight: .bold)).foregroundColor(p.b800)
                    Spacer()
                    stepper("−", "قدّم \(names[i]) دقيقة") { adjust[i] = max(-adjustMax, adjust[i] - 1) }
                    Text(adjust[i] == 0 ? "بلا ضبط" : adjust[i] > 0 ? "+\(adjust[i]) د" : "−\(-adjust[i]) د")
                        .font(.app(size: 13, weight: .semibold)).foregroundColor(p.b600)
                        .frame(width: 70)
                    stepper("+", "أخّر \(names[i]) دقيقة") { adjust[i] = min(adjustMax, adjust[i] + 1) }
                }
                .padding(.horizontal, 12).padding(.vertical, 8)
                .background(RoundedRectangle(cornerRadius: 14).stroke(p.b100, lineWidth: 1))
            }
            Button { adjust = [0, 0, 0, 0, 0] } label: {
                Text("أعِدها كلَّها إلى الحساب").font(.app(size: 13, weight: .bold)).foregroundColor(p.b700)
                    .frame(maxWidth: .infinity).padding(.vertical, 11)
                    .background(RoundedRectangle(cornerRadius: 14).fill(p.b50))
            }
            .buttonStyle(Pressable())
        }
        .padding(18)
        .card()
    }

    private func stepper(_ label: String, _ spoken: String, _ tap: @escaping () -> Void) -> some View {
        Button(action: tap) {
            Text(label).font(.app(size: 16, weight: .bold)).foregroundColor(p.b700)
                .frame(width: 34, height: 30)
                .background(RoundedRectangle(cornerRadius: 10).stroke(p.b200, lineWidth: 1))
                .tapArea(7)
        }
        .buttonStyle(Pressable())
        .accessibilityLabel(spoken)
    }

    // MARK: قطع

    private func labeled<V: View>(_ title: String, @ViewBuilder _ content: () -> V) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title).font(.app(size: 12.5, weight: .bold)).foregroundColor(p.b700)
            content()
        }
    }

    private func hint(_ text: String) -> some View {
        Text(text).font(.app(size: 11.5)).foregroundColor(p.b500)
            .lineSpacing(3)
            .fixedSize(horizontal: false, vertical: true)
    }

    private func toggle(_ i: Int) {
        let l = letters[i]
        var set = Set(notify)
        if set.contains(l) { set.remove(l) } else { set.insert(l) }
        notify = String(letters.filter { set.contains($0) })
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
        country = st.str("country")
        city = st.str("city")
        tz = st.str("timezone").isEmpty ? (repo.snap?.tz ?? "") : st.str("timezone")
        method = st.str("method")
        asr = st.str("asr_madhhab")
        notify = st.str("notify")
        sound = st.str("sound").isEmpty ? "adhan" : st.str("sound")
        before = st.int("before")
        let adj = ((st["adjust"] as? [Any]) ?? []).compactMap { ($0 as? NSNumber)?.intValue }
        adjust = (0..<5).map { $0 < adj.count ? adj[$0] : 0 }

        countries = o.strings("countries")
        if let c = o["cities"] as? [String: Any] {
            var map: [String: [String]] = [:]
            for (k, v) in c { map[k] = (v as? [Any])?.compactMap { $0 as? String } ?? [] }
            cities = map
        }
        zones = o.arr("timezones").map { Zone(id: $0.str("id"), label: $0.str("label")) }
        methods = o.arr("methods").map { PickOpt(id: $0.str("id"), label: $0.str("label"), note: $0.str("note")) }
        sounds = o.arr("sounds").map { PickOpt(id: $0.str("id"), label: $0.str("label"), note: $0.str("note")) }
        beforeMax = o.int("before_max", 60)
        adjustMax = o.int("adjust_max", 30)
        soundTitle = o.obj("sound_file")?.str("title") ?? ""
        fajrTitle = o.obj("fajr_file")?.str("title") ?? ""
        loaded = true
    }

    private func load() async {
        if Demo.on {
            days = repo.snap?.prayers ?? []
            place = repo.snap?.place ?? ""
            tz = repo.snap?.tz ?? ""
            notify = "fdami"
            country = "تركيا"
            city = "إسطنبول"
            tz = "Europe/Istanbul"
            zones = [Zone(id: "Europe/Istanbul", label: "تركيا — إسطنبول")]
            countries = ["سوريا", "تركيا", "لبنان"]
            cities = ["تركيا": ["إسطنبول", "أنقرة", "غازي عنتاب"]]
            methods = [PickOpt(id: "diyanet", label: "رئاسةُ الشؤون الدينيّة التركيّة (Diyanet)", note: "المعمولُ به في تركيا — وعليه مواقيتُ مساجدها")]
            method = "diyanet"
            sounds = [PickOpt(id: "adhan", label: "أذانُ الملتقى", note: "التسجيلُ الذي اختاره الإشرافُ — يُرفع كاملاً، ويعمل بلا شبكة")]
            loaded = true
            return
        }
        if !loaded, let data = UserDefaults.standard.data(forKey: "prayer.doc"),
           let o = (try? JSONSerialization.jsonObject(with: data)) as? JSON {
            apply(o)
        }
        do {
            let o = try await Net.get("/api/app/v1/prayer")
            apply(o)
            note = ""
            if let data = try? JSONSerialization.data(withJSONObject: o) {
                UserDefaults.standard.set(data, forKey: "prayer.doc")
            }
        } catch {
            if !loaded { note = Net.message(error) }
        }
    }

    private func save() async {
        if Demo.on { return }
        saving = true
        defer { saving = false }
        do {
            let o = try await Net.send("POST", "/api/app/v1/prayer", [
                "country": country, "city": city, "timezone": tz, "method": method,
                "asr_madhhab": asr, "notify": notify, "sound": sound, "before": before, "adjust": adjust,
            ])
            apply(o)
            note = "حُفظت إعدادات الصلاة."
            noteOk = true
            if let data = try? JSONSerialization.data(withJSONObject: o) {
                UserDefaults.standard.set(data, forKey: "prayer.doc")
            }
            /* تُحدَّث المواقيتُ في الجهاز ثمّ تُعاد مواعيدُ الأذان بالإعداد الجديد */
            await repo.refresh()
            await Prayers.reschedule(repo.snap)
        } catch {
            note = Net.message(error)
            noteOk = false
        }
    }
}
