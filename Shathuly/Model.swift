import Foundation

/// قراءةُ الأجوبة بتساهل: مفتاحٌ غائبٌ أو `null` يُقرأ فراغاً أو صفراً، ولا يُخفق
/// شيء — فالخادمُ يزيد مفاتيحَ بعد النشر، والنسخُ القديمةُ تبقى تعمل.
typealias JSON = [String: Any]

extension Dictionary where Key == String, Value == Any {
    func str(_ k: String) -> String {
        if let s = self[k] as? String { return s == "null" ? "" : s }
        if let n = self[k] as? NSNumber { return n.stringValue }
        return ""
    }

    func int(_ k: String, _ fallback: Int = 0) -> Int {
        if let n = self[k] as? NSNumber { return n.intValue }
        if let s = self[k] as? String, let i = Int(s) { return i }
        return fallback
    }

    func bool(_ k: String, _ fallback: Bool = false) -> Bool {
        if let b = self[k] as? Bool { return b }
        if let n = self[k] as? NSNumber { return n.boolValue }
        return fallback
    }

    func obj(_ k: String) -> JSON? { self[k] as? JSON }

    func arr(_ k: String) -> [JSON] {
        (self[k] as? [Any])?.compactMap { $0 as? JSON } ?? []
    }

    func isNull(_ k: String) -> Bool { self[k] == nil || self[k] is NSNull }
}

// MARK: - الأوراد

struct Ref: Identifiable, Hashable {
    let id: String
    let kind: String
    let title: String
    /// مسارٌ في الموقع (يُفتح داخل التطبيق) أو رابطٌ خارجيّ.
    let url: String
    let inside: Bool
    /// أللتسجيل نصٌّ يُقرأ معه؟ ورقمُ ذلك النصّ إن كان مادّةً في المكتبة.
    var hasText = false
    var textId = ""

    var icon: String {
        switch kind {
        case "audio": return "🎧"
        case "link": return "🔗"
        case "text": return "📖"
        default: return "📕"
        }
    }
}

struct Wird: Identifiable, Hashable {
    let id: String
    let title: String
    let description: String
    let category: String
    let target: Int
    let unit: String
    let prayer: String
    let prayerAt: String
    let createdAt: String
    let refs: [Ref]
    /// صفرٌ للأحد … ستّةٌ للسبت؛ وسالبٌ للورد اليوميّ.
    let weekday: Int
    /// نصُّ الورد الخاصّ (من 2.114) — فارغٌ لما سواه.
    let body: String
    /// أيّامُ الورد الخاصّ (فارغةٌ: كلَّ يوم)، ووقتُه «17:30»، وأيُذكَّر به.
    var days: [Int] = []
    var atTime = ""
    var remind = false

    func onDay(_ date: String) -> Bool {
        let d = Clock.weekday(date)
        return days.isEmpty ? weekday < 0 || weekday == d : days.contains(d)
    }

    func activeOn(_ date: String) -> Bool { (createdAt.isEmpty || createdAt <= date) && onDay(date) }

    /// «٣٣ مرّة» بفراغٍ لا يُكسر بين العدد والوحدة.
    var amount: String {
        unit.isEmpty ? "\(target)" : "\(target)\u{00A0}\(unit)"
    }

    static let days = Clock.arDays

    static func parse(_ w: JSON) -> Wird {
        var refs: [Ref] = []
        for r in w.arr("refs") {
            let kind = r.str("kind")
            let id = r.str("id")
            let inside = kind == "audio" || kind == "pdf" || kind == "text"
            let url: String
            if kind == "text" {
                url = "/library/\(id)"
            } else if inside {
                url = r.str("file_url").isEmpty ? "" : "/library/\(id)"
            } else {
                url = r.str("link_url")
            }
            if url.isEmpty { continue }
            refs.append(Ref(id: id, kind: kind, title: r.str("title"), url: url, inside: inside,
                            hasText: r.bool("has_text"), textId: r.isNull("text_id") ? "" : r.str("text_id")))
        }
        let wd = w.isNull("weekday") ? -1 : w.int("weekday", -1)
        return Wird(
            id: w.str("id"),
            title: w.str("title"),
            description: w.str("description"),
            category: w.str("category"),
            target: w.int("target_count"),
            unit: w.str("unit"),
            prayer: w.str("prayer"),
            prayerAt: w.str("prayer_at"),
            createdAt: String(w.str("created_at").prefix(10)),
            refs: refs,
            weekday: (0...6).contains(wd) ? wd : -1,
            body: w.str("body"),
            days: ((w["days"] as? [Any]) ?? []).compactMap { ($0 as? NSNumber)?.intValue }.filter { (0...6).contains($0) },
            atTime: w.isNull("at_time") ? "" : w.str("at_time"),
            remind: w.bool("remind")
        )
    }
}

/// تعليمُ وردٍ في يوم — يُكتب في الجهاز أوّلاً ثمّ يُرسل.
struct LogRow: Codable, Hashable {
    let awradId: String
    let date: String
    let done: Bool
    let count: Int
    let updatedAt: String
    var dirty: Bool = false

    var key: String { "\(date)|\(awradId)" }

    static func parseList(_ items: [JSON]) -> [LogRow] {
        items.compactMap { l in
            let id = l.str("awrad_id"), day = l.str("log_date"), at = l.str("updated_at")
            if id.isEmpty || day.isEmpty || at.isEmpty { return nil }
            return LogRow(awradId: id, date: day, done: l.bool("done"), count: l.int("count_done"), updatedAt: at)
        }
    }
}

// MARK: - الصلاة والطقس

struct PrayerDay {
    let date: String
    let fajr: Date?
    let sunrise: Date?
    let dhuhr: Date?
    let asr: Date?
    let maghrib: Date?
    let isha: Date?
    let estimated: Bool

    var five: [(String, Date?)] {
        [("الفجر", fajr), ("الظهر", dhuhr), ("العصر", asr), ("المغرب", maghrib), ("العشاء", isha)]
    }

    /// السطرُ المعروض: الشروقُ بين الفجر والظهر، ورقمُه سالبٌ فليس صلاة.
    var shown: [(String, Date?, Int)] {
        [("الفجر", fajr, 0), ("الشروق", sunrise, -1), ("الظهر", dhuhr, 1),
         ("العصر", asr, 2), ("المغرب", maghrib, 3), ("العشاء", isha, 4)]
    }
}

struct Weather {
    let kind: String
    let temp: Int?
    let text: String
}

// MARK: - نداءُ الإقلاع

/// كلُّ ما تحتاجه الرئيسيّةُ والأوراد — من `/api/app/v1/bootstrap`.
struct Snapshot {
    let fetchedAt: Date
    let today: String
    let hizbHadith: String
    let hizbSource: String
    let userName: String
    /// صورةُ العضو — لشريط الأعلى كالموقع.
    var avatar: String = ""
    /// «حجم الخط» المحفوظ في حسابه (٩٠–١٣٠).
    var fontScale: Int = 100
    /// يُنشئ الغرف ويراسل الشيخ (المشرفُ ومسؤولُ المذاكرات) — غيرُ `canRooms` (أيدير غرفةً الآن).
    var canCreateRooms: Bool = false
    /// أهو الشيخُ نفسُه؟ — فلا تظهر له «مراسلة الشيخ».
    var isSheikh: Bool = false
    let role: String
    let tz: String
    let place: String
    let weather: Weather?
    let awrad: [Wird]
    let mine: [Wird]
    let prayers: [PrayerDay]
    let expected: [String: Int]
    let unread: Int
    let commitment: Int
    let khalwa: Bool
    let canOrganize: Bool
    let joinsPending: Int
    let canKhalwa: Bool
    let khalwaPending: Int
    let canRooms: Bool
    let roomsPending: Int
    let khalwaOpen: Bool
    let dueWird: String
    let streak: Int
    let nextWird: String
    let nextWirdAt: Date?
    let hijriOffset: Int
    let tasbih: [TasbihItem]
    /// تنبيهُ الصلاة: حروفُ الصلوات المنبَّه لها (`fdami`)، والصوت، وكم دقيقةً قبلها.
    let prayerNotify: String
    let prayerSound: String
    let prayerBefore: Int

    var isAdmin: Bool { role == "admin" }

    var firstName: String {
        let t = userName.trimmingCharacters(in: .whitespaces)
        if t.isEmpty { return "أخي" }
        return t.split(separator: " ").first.map(String.init) ?? t
    }

    func awradOn(_ date: String) -> [Wird] { awrad.filter { $0.activeOn(date) } }
    func mineOn(_ date: String) -> [Wird] { mine.filter { $0.activeOn(date) } }

    func prayersToday() -> PrayerDay? {
        prayers.first { $0.date == today } ?? prayers.first
    }

    func nextPrayer(_ now: Date) -> (String, Date)? {
        for day in prayers {
            for (name, at) in day.five {
                if let at, at > now { return (name, at) }
            }
        }
        return nil
    }

    static func parse(_ o: JSON, fetchedAt: Date) -> Snapshot {
        let user = o.obj("user") ?? [:]
        let site = o.obj("site") ?? [:]
        let stats = o.obj("stats") ?? [:]

        let prayers = o.arr("prayers").map { p in
            PrayerDay(
                date: p.str("date"),
                fajr: Clock.parse(p.str("fajr")),
                sunrise: Clock.parse(p.str("sunrise")),
                dhuhr: Clock.parse(p.str("dhuhr")),
                asr: Clock.parse(p.str("asr")),
                maghrib: Clock.parse(p.str("maghrib")),
                isha: Clock.parse(p.str("isha")),
                estimated: p.bool("estimated")
            )
        }

        var expected: [String: Int] = [:]
        for h in o.arr("history") { expected[h.str("log_date")] = h.int("expected") }

        var weather: Weather?
        if let w = o.obj("weather"), !w.str("kind").isEmpty {
            weather = Weather(kind: w.str("kind"), temp: w.isNull("temp") ? nil : w.int("temp"), text: w.str("text"))
        }

        let offset = site.int("hijri_offset")
        return Snapshot(
            fetchedAt: fetchedAt,
            today: o.str("today"),
            hizbHadith: site.str("hizb_hadith"),
            hizbSource: site.str("hizb_hadith_source"),
            userName: user.str("full_name"),
            avatar: user.str("avatar_url"),
            fontScale: min(130, max(90, user.int("font_scale", 100))),
            canCreateRooms: user.bool("can_create_rooms", user.str("role") == "admin" || user.bool("rooms_officer")),
            isSheikh: user.bool("is_sheikh"),
            role: user.str("role").isEmpty ? "member" : user.str("role"),
            tz: user.str("timezone"),
            place: o.str("place"),
            weather: weather,
            awrad: o.arr("awrad").map(Wird.parse),
            mine: o.arr("my_awrad").map(Wird.parse),
            prayers: prayers,
            expected: expected,
            unread: stats.int("unread"),
            commitment: stats.int("commitment"),
            khalwa: user.bool("khalwa"),
            canOrganize: user.bool("can_joins", user.bool("can_organize")),
            joinsPending: stats.int("joins_pending"),
            canKhalwa: user.bool("can_khalwa"),
            khalwaPending: stats.int("khalwa_pending"),
            canRooms: user.bool("can_rooms"),
            roomsPending: stats.int("rooms_pending"),
            khalwaOpen: user.bool("khalwa_open", true),
            dueWird: stats.str("due_wird"),
            streak: stats.int("streak"),
            nextWird: stats.str("next_wird"),
            nextWirdAt: Clock.parse(stats.str("next_wird_at")),
            hijriOffset: (-2...2).contains(offset) ? offset : 0,
            tasbih: TasbihItem.parseList(o.arr("tasbih_items")),
            prayerNotify: user.str("prayer_notify"),
            prayerSound: user.str("prayer_sound").isEmpty ? "adhan" : user.str("prayer_sound"),
            prayerBefore: max(0, min(60, user.int("prayer_before")))
        )
    }
}

// MARK: - بقيّةُ الرئيسيّة

struct Poll: Identifiable {
    let id: String
    let question: String
    let options: [String]
    let myAnswer: Int
    let closesAt: Date?
    let answers: Int
}

struct Member: Identifiable {
    let id: String
    let name: String
    let avatar: String

    var firstName: String {
        let t = name.trimmingCharacters(in: .whitespaces)
        if t.isEmpty { return "عضو" }
        return t.split(separator: " ").first.map(String.init) ?? t
    }
}

/// ما يحتاج الشبكةَ قطعاً — من `/api/app/v1/home`.
struct HomeData {
    let missing: [String]
    let completion: Int
    let polls: [Poll]
    let itikafTitle: String
    let itikafLine: String
    let liveOn: Bool
    let liveConfigured: Bool
    let listeners: Int
    let newest: [Member]
    /// «اربط حسابك بجوجل» (2.117): معرّفُ الموقع عند جوجل، وأمربوطٌ حسابُه
    let googleClient: String
    let googleLinked: Bool

    static func parse(_ o: JSON) -> HomeData {
        let prof = o.obj("profile") ?? [:]
        let itikaf = o.obj("itikaf")
        let live = o.obj("live") ?? [:]

        let missing = ((prof["missing"] as? [Any]) ?? []).compactMap { $0 as? String }.filter { !$0.isEmpty }

        let polls: [Poll] = o.arr("polls").compactMap { p in
            let opts = ((p["options"] as? [Any]) ?? []).map { "\($0)" }
            if opts.isEmpty { return nil }
            return Poll(
                id: p.str("id"),
                question: p.str("question"),
                options: opts,
                myAnswer: p.isNull("my_answer") ? -1 : p.int("my_answer", -1),
                closesAt: Clock.parse(p.str("closes_at")),
                answers: p.int("answers_count")
            )
        }

        return HomeData(
            missing: missing,
            completion: prof.int("pct", 100),
            polls: polls,
            itikafTitle: itikaf?.str("title") ?? "",
            itikafLine: itikaf?.str("line") ?? "",
            liveOn: live.bool("live"),
            liveConfigured: live.bool("configured"),
            listeners: live.int("listeners"),
            newest: o.arr("newest").map { Member(id: $0.str("id"), name: $0.str("full_name"), avatar: $0.str("avatar_url")) },
            googleClient: o.obj("oauth")?.str("google_client") ?? "",
            /* جوابٌ قديمٌ بلا المفتاح: كأنّه مربوط — فلا تظهر البطاقة */
            googleLinked: o.obj("oauth")?.bool("google_linked", true) ?? true
        )
    }
}
