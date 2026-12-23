import UIKit

/// بياناتٌ صوريّةٌ للتصوير على المحاكي — تُفتح بوسيطِ تشغيلٍ لا يصل إليه المستخدم
/// (`-demo` ومعه `-screen home|awrad`)، فلا دخولَ ولا شبكة. وبها تُلتقط صورُ
/// المتجر وصورُ الفحص في البناء الآليّ.
enum Demo {
    /// للتصوير على أجهزة البناء وحدها — ولا يدخل نسخةَ المتجر ولا نسخةَ التجربة.
    #if DEBUG
    static var on: Bool { ProcessInfo.processInfo.arguments.contains("-demo") }
    #else
    static let on = false
    #endif

    static var screen: String {
        let a = ProcessInfo.processInfo.arguments
        if let i = a.firstIndex(of: "-screen"), i + 1 < a.count { return a[i + 1] }
        return "home"
    }

    /// صورةٌ مرسومةٌ لشاشة القصّ.
    static func picture() -> UIImage {
        UIGraphicsImageRenderer(size: CGSize(width: 900, height: 1300)).image { c in
            UIColor(red: 0.55, green: 0.72, blue: 0.64, alpha: 1).setFill()
            c.fill(CGRect(x: 0, y: 0, width: 900, height: 1300))
            UIColor(red: 0.18, green: 0.4, blue: 0.3, alpha: 1).setFill()
            c.cgContext.fillEllipse(in: CGRect(x: 270, y: 380, width: 360, height: 400))
            c.cgContext.fillEllipse(in: CGRect(x: 100, y: 830, width: 700, height: 700))
        }
    }

    static let tz = "Europe/Istanbul"

    private static func at(_ h: Int, _ m: Int) -> String {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = Clock.zone(tz)
        let start = cal.startOfDay(for: Date())
        let d = start.addingTimeInterval(TimeInterval(h * 3600 + m * 60))
        return Clock.stamp(d)
    }

    static func bootstrap() -> JSON {
        let today = Clock.today(tz)
        var history: [JSON] = []
        for i in 0..<14 { history.append(["log_date": Clock.shift(today, -i), "expected": 5]) }
        let awrad: [JSON] = [
            ["id": "d1", "title": "الاستغفار", "target_count": 100, "unit": "مرة", "category": "الأذكار اليوميّة", "created_at": "2025-01-01"],
            ["id": "d2", "title": "الصلاة على النبيّ ﷺ", "target_count": 100, "unit": "مرة", "category": "الأذكار اليوميّة", "created_at": "2025-01-01"],
            ["id": "d3", "title": "الوظيفة", "target_count": 1, "unit": "مرة", "description": "بعد صلاة الصبح أو المغرب", "category": "الأوراد", "created_at": "2025-01-01"],
            ["id": "d4", "title": "قراءة القرآن", "target_count": 1, "unit": "جزء", "category": "القرآن", "created_at": "2025-01-01"],
            ["id": "d5", "title": "صلاة الضحى", "target_count": 2, "unit": "ركعة", "prayer": "duha", "prayer_at": "وقتها من 7:52 ص", "created_at": "2025-01-01"],
        ]
        let site: JSON = [
            "name": Site.name,
            "hizb_hadith": "من نام عن حزبه أو عن شيءٍ منه فقرأه فيما بين صلاة الفجر وصلاة الظهر كُتب له كأنّما قرأه من الليل",
            "hizb_hadith_source": "رواه مسلم",
        ]
        let user: JSON = ["id": "u1", "full_name": "محمد أحمد", "role": "member", "timezone": tz, "khalwa_open": true]
        let stats: JSON = ["unread": 3, "commitment": 86, "streak": 12, "next_wird": "الوظيفة", "next_wird_at": at(18, 10)]
        let weather: JSON = ["kind": "clear", "temp": 14, "text": "صافٍ"]
        let mine: [JSON] = [
            ["id": "m1", "title": "سورة يس", "target_count": 1, "unit": "مرة", "created_at": "2025-01-01", "body": "بِسْمِ اللَّهِ الرَّحْمَٰنِ الرَّحِيمِ"],
        ]
        let prayer: JSON = [
            "date": today,
            "fajr": at(6, 32), "sunrise": at(8, 2), "dhuhr": at(13, 4),
            "asr": at(15, 25), "maghrib": at(17, 45), "isha": at(19, 10),
        ]
        var o: JSON = [:]
        o["today"] = today
        o["server_time"] = Clock.stamp(Date())
        o["site"] = site
        o["user"] = user
        o["stats"] = stats
        o["place"] = "إسطنبول"
        o["weather"] = weather
        o["awrad"] = awrad
        o["my_awrad"] = mine
        o["history"] = history
        o["prayers"] = [prayer]
        let tasbih: [JSON] = [
            ["id": "t1", "title": "أستغفر الله", "target": 100, "at": "fajr"],
            ["id": "t2", "title": "اللهمّ صلِّ على سيّدنا محمّد", "target": 100, "at": ""],
            ["id": "t3", "title": "لا إله إلّا الله", "target": 100, "at": "maghrib"],
        ]
        o["tasbih_items"] = tasbih
        return o
    }

    static func logs() -> [LogRow] {
        let today = Clock.today(tz)
        var out: [LogRow] = []
        let stamp = Clock.stamp(Date().addingTimeInterval(-3600))
        for id in ["d1", "d2", "d3"] {
            out.append(LogRow(awradId: id, date: today, done: true, count: 1, updatedAt: stamp))
        }
        let pattern = [5, 4, 5, 3, 5, 5, 2, 4, 5, 5, 4, 1, 5]
        for (i, n) in pattern.enumerated() {
            let d = Clock.shift(today, -(i + 1))
            for id in ["d1", "d2", "d3", "d4", "d5"].prefix(n) {
                out.append(LogRow(awradId: id, date: d, done: true, count: 1, updatedAt: stamp))
            }
        }
        return out
    }

    static func home() -> JSON {
        let profile: JSON = ["missing": [String](), "pct": 100]
        let poll: JSON = [
            "id": "p1",
            "question": "ما الوقت الأنسب لمجلس الذكر الأسبوعيّ؟",
            "options": ["ليلة الجمعة بعد العشاء", "يوم الجمعة بعد العصر", "ليلة الإثنين"],
            "my_answer": 0,
            "answers_count": 37,
        ]
        let live: JSON = ["configured": true, "live": false, "listeners": 0]
        let names = ["عبد الله", "يوسف", "عمر", "إبراهيم", "خالد", "حسن"]
        let newest: [JSON] = names.enumerated().map { ["id": "n\($0.offset)", "full_name": $0.element] }
        var o: JSON = [:]
        o["profile"] = profile
        o["polls"] = [poll]
        o["live"] = live
        o["newest"] = newest
        return o
    }
}

extension Demo {
    static func majalis() -> JSON {
        let cities: [JSON] = [
            ["id": "c1", "name": "إسطنبول", "mine": true],
            ["id": "c2", "name": "حلب"],
            ["id": "c3", "name": "غازي عنتاب"],
            ["id": "c4", "name": "عمّان"],
        ]
        let items: [JSON] = [
            ["id": "m1", "city_id": "c1", "title": "مجلس الذكر الأسبوعيّ", "days": [4], "days_text": "كلّ خميس", "time_text": "بعد صلاة العشاء", "minutes": 1200, "place": "جامع الفاتح"],
            ["id": "m2", "city_id": "c1", "title": "درس الشمائل", "days": [0, 3], "days_text": "الأحد والأربعاء", "time_text": "بعد المغرب", "minutes": 1080, "place": "قاعة الملتقى"],
            ["id": "m3", "city_id": "c2", "title": "الحضرة", "days": [5], "days_text": "كلّ جمعة", "time_text": "بعد العصر", "minutes": 930, "place": "الجامع الكبير"],
            ["id": "m4", "city_id": "c3", "title": "مجلس القرآن", "days": [1, 2, 3], "days_text": "الإثنين إلى الأربعاء", "time_text": "8:00 م", "minutes": 1200, "place": "مسجد الحيّ"],
        ]
        var o: JSON = [:]
        o["cities"] = cities
        o["majalis"] = items
        return o
    }

    static func members() -> JSON {
        let names = ["أحمد العلي", "محمود الحسن", "يوسف الشامي", "عمر الحلبي", "إبراهيم خليل", "خالد النجّار", "حسن الأيّوبي", "عبد الرحمن سعيد"]
        let places = [("إسطنبول", "تركيا"), ("حلب", "سوريا"), ("غازي عنتاب", "تركيا"), ("عمّان", "الأردنّ")]
        let jobs = ["طالب علم", "مهندس", "طبيب", "مدرّس"]
        var list: [JSON] = []
        for (i, n) in names.enumerated() {
            let pl = places[i % places.count]
            var m: JSON = ["id": "u\(i)", "full_name": n, "city": pl.0, "country": pl.1, "occupation": jobs[i % jobs.count]]
            m["online"] = i % 3 == 0
            m["is_admin"] = i == 1
            list.append(m)
        }
        return ["members": list]
    }
}

extension Demo {
    static func library() -> JSON {
        let rows: [(String, String, String, String, Int)] = [
            ("الحكم العطائيّة", "ابن عطاء الله السكندريّ", "التصوّف", "pdf", 0),
            ("شرح الوظيفة", "الشيخ", "الأوراد", "text", 0),
            ("مجلس الذكر — تسجيل", "الملتقى", "الدروس", "audio", 0),
            ("لطائف المنن", "ابن عطاء الله", "التصوّف", "pdf", 0),
            ("سورة الفاتحة", "", "القرآن الكريم", "text", 1),
            ("سورة البقرة", "", "القرآن الكريم", "text", 2),
            ("سورة يس", "", "القرآن الكريم", "text", 36),
        ]
        var items: [JSON] = []
        for (i, r) in rows.enumerated() {
            var it: JSON = ["id": r.4 == 2 ? suraId : "l\(i)", "title": r.0, "author": r.1, "category": r.2, "kind": r.3, "hits": 40 - i * 3, "size_bytes": 2_400_000 - i * 100_000]
            if r.4 > 0 { it["quran_sura"] = r.4 }
            if i == 0 { it["progress_page"] = 37; it["progress_at"] = Clock.stamp(Date().addingTimeInterval(-3600)); it["favorite"] = true }
            items.append(it)
        }
        /* للتصميم الجديد: مادّةٌ بصيغتين، وسلسلةٌ بحلقاتها، ومقطع */
        func add(_ id: String, _ title: String, _ by: String, _ cat: String, _ kind: String, _ days: Double, _ more: JSON = [:]) {
            var it: JSON = ["id": id, "title": title, "author": by, "category": cat, "kind": kind, "hits": 12, "file_url": "/api/uploads/x",
                            "created_at": Clock.stamp(Date().addingTimeInterval(-86400 * days))]
            for (k, v) in more { it[k] = v }
            items.append(it)
        }
        add(audioId, "الوظيفة الشاذليّة", "الملتقى", "الأوراد والأذكار", "audio", 2, ["duration_seconds": 562, "text_id": "w1", "has_text": true,
            "progress_seconds": 143, "progress_pct": 0.25, "progress_at": Clock.stamp(Date().addingTimeInterval(-1800))])
        add("w1", "الوظيفة الشاذليّة", "الملتقى", "الأوراد والأذكار", "text", 3, ["size_bytes": 5200])
        for n in 0..<4 { add("s\(n)", "مجلس الحِكَم", "الشيخ", "دروس", "audio", Double(1 + n * 7), ["duration_seconds": 3100 + n * 240, "broadcast": true]) }
        add("v1", "أمسيةٌ في المديح", "فرقة الملتقى", "إنشاد", "link", 5, ["link_url": "https://www.youtube.com/watch?v=aaaaaaaaaaa", "duration_seconds": 754])
        return ["categories": ["التصوّف", "الأوراد", "الدروس", "القرآن الكريم"], "items": items]
    }
}

extension Demo {
    static func conversations() -> JSON {
        let rows: [(String, String, String, String, Int, Bool)] = [
            ("room", "الساحة العامة", "", "بارك الله فيكم، موعد المجلس الليلة بعد العشاء", 3, false),
            ("dm", "", "أحمد العلي", "جزاك الله خيراً على الكتاب", 1, true),
            ("room", "مذاكرة الحِكَم", "", "الحكمة الحادية عشرة غداً إن شاء الله", 0, false),
            ("dm", "", "يوسف الشامي", "وعليكم السلام ورحمة الله", 0, false),
        ]
        var list: [JSON] = []
        for (i, r) in rows.enumerated() {
            var c: JSON = ["id": "c\(i)", "type": r.0, "title": r.1, "other_name": r.2, "last_message": r.3, "unread": r.4]
            c["other_online"] = r.5
            if i == 0 { c["pinned"] = true }
            if i == 2 { c["muted"] = true }
            if i == 3 { c["last_mine"] = true; c["last_status"] = "read" }
            c["last_at"] = Clock.stamp(Date().addingTimeInterval(TimeInterval(-600 * (i * i + 1))))
            list.append(c)
        }
        return ["conversations": list]
    }

    static func rooms() -> JSON {
        let list: [JSON] = [
            ["id": "c0", "title": "الساحة العامة", "members_count": 312, "is_member": true],
            ["id": "c2", "title": "مذاكرة الحِكَم", "members_count": 48, "is_member": true, "approval": true],
            ["id": "r3", "title": "حلقة التجويد", "members_count": 27, "approval": true],
            ["id": "r4", "title": "أخبار المجالس", "members_count": 190],
        ]
        return ["rooms": list]
    }
}

extension Demo {
    static let memberId = "00000000-0000-4000-8000-000000000001"

    /// صفحةُ عضوٍ صوريّة — للتصوير.
    static func member() -> MemberProfile {
        MemberProfile.parse([
            "id": memberId, "full_name": "أحمد العلي", "city": "إسطنبول", "country": "تركيا",
            "nationality": "سوريّ", "occupation": "طالب علم", "occupation_details": "يدرس في كلّيّة الشريعة",
            "marital_status": "متزوّج", "khalwa": true, "age": 31, "study_level": "إجازة جامعيّة",
            "study_major": "الشريعة", "specialty": "الفقه الشافعيّ", "hifz_label": "خمسة عشر جزءاً",
            "joined_year": 2015, "books_studied": "الحكم العطائيّة، والرسالة القشيريّة",
            "bio": "اللهمّ اجعلنا من الذاكرين الشاكرين.", "online": true,
            "created_at": "2024-03-10T09:00:00.000Z",
        ])
    }
}

extension Demo {
    /// ملفُّ «حسابي» صوريّاً — للتصوير.
    static func profile() -> JSON {
        [
            "id": "me", "full_name": "محمد الخير", "email": "demo@example.com", "phone": "+90 555 000 00 00",
            "birth_date": "1990-05-01", "nationality": "سوري", "country": "تركيا", "city": "إسطنبول",
            "occupation": "مهندس", "study_level": "بكالوريوس", "marital_status": "متزوج",
            "bio": "اللهمّ اجعلنا من الذاكرين.", "khalwa": false, "joined_year": 2016, "hifz_juz": 10,
            "role": "member", "ijaza_files": [String](),
        ]
    }
}

extension Demo {
    static let bookId = "00000000-0000-4000-8000-000000000002"
    static func nafahat() -> JSON {
        ["today": ["id": "n1", "kind": "hikma", "body": "نصٌّ للتجربة يظهر في مكان النفحة", "source": "المصدر"]]
    }

    static let audioId = "00000000-0000-4000-8000-000000000004"

    /// تسجيلٌ مع نصّه وتوقيتِ كلماته (كلامٌ للتجربة لا وردٌ حقيقيّ) — للتصوير.
    static func audio() -> JSON {
        let body = "نصٌّ للتجربة\n\n" + Array(repeating: "هذا كلامٌ يُكتب هنا للتجربة وحدَها، تتلوّن فيه الكلمةُ التي يبلغها التسجيل، ويتحرّك معها النصُّ سطراً سطراً حتّى يبلغ آخرَه.", count: 9).joined(separator: "\n\n")
        let count = body.split(whereSeparator: \.isWhitespace).count
        let step = 560.0 / Double(count)
        let rows = (0..<count).map { [Double($0) * step, Double($0 + 1) * step, Double($0)] }
        let words = (try? JSONSerialization.data(withJSONObject: ["n": count, "rows": rows])).flatMap { String(data: $0, encoding: .utf8) } ?? ""
        return ["id": audioId, "title": "الوظيفة الشاذليّة", "author": "الملتقى", "category": "الأوراد والأذكار", "kind": "audio",
                "file_url": "/api/uploads/x", "hits": 31, "text_id": "w1", "text_title": "الوظيفة الشاذليّة", "text_body": body,
                "follow_words": words, "duration_seconds": 562, "progress_seconds": 143, "description": "نبذةٌ قصيرةٌ عن التسجيل."]
    }

    static let threadId = "00000000-0000-4000-8000-000000000003"
    static let suraId = "00000000-0000-4000-8000-000000000005"

    /// مادّةُ نصٍّ صوريّة — للتصوير.
    static func book() -> JSON {
        [
            "id": bookId, "title": "الحكم العطائيّة", "author": "ابن عطاء الله السكندريّ",
            "category": "التصوّف", "kind": "text", "description": "متنٌ في السلوك يُقرأ ويُشرح في المجالس.", "hits": 27,
            "body": "مِن علامة الاعتماد على العمل نقصانُ الرجاء عند وجود الزلل.\n\nإرادتُك التجريدَ مع إقامة الله إيّاك في الأسباب من الشهوة الخفيّة، وإرادتُك الأسبابَ مع إقامة الله إيّاك في التجريد انحطاطٌ عن الهمّة العليّة.\n\nسوابقُ الهمم لا تخرق أسوارَ الأقدار.",
        ]
    }

    /// محادثةٌ صوريّة في غرفة — للتصوير.
    static func thread() -> JSON {
        let people: [JSON] = [
            ["id": "me", "full_name": "محمد الخير"],
            ["id": "u1", "full_name": "أحمد العلي", "online": true],
            ["id": "u2", "full_name": "يوسف الشامي", "is_admin": true],
        ]
        let rows: [(String, String, String, String)] = [
            ("m1", "u2", "السلام عليكم ورحمة الله، موعد المجلس الليلة بعد العشاء بإذن الله.", ""),
            ("m2", "u1", "وعليكم السلام ورحمة الله، جزاكم الله خيراً.", ""),
            ("m3", "me", "بارك الله فيكم، هل يُقرأ فيه من الحكم العطائيّة؟", ""),
            ("m4", "u2", "نعم، نبدأ من الحكمة العاشرة.", "m3"),
            ("m5", "u1", "اللهمّ صلِّ على سيّدنا محمّد وعلى آله وصحبه وسلّم", ""),
        ]
        var msgs: [JSON] = []
        for (i, r) in rows.enumerated() {
            var m: JSON = ["id": r.0, "sender_id": r.1, "content": r.2,
                           "created_at": "2026-12-16T1\(i):1\(i):00.000Z", "kind": "text"]
            if !r.3.isEmpty {
                m["reply_to"] = r.3
                m["reply_sender_id"] = "me"
                m["reply_content"] = "بارك الله فيكم، هل يُقرأ فيه من الحكم العطائيّة؟"
            }
            if r.0 == "m1" { m["reactions"] = [["e": "🌹", "u": "u1"], ["e": "🌹", "u": "me"], ["e": "👍", "u": "u3"]] }
            if r.0 == "m5" { m["forwarded"] = true }
            msgs.append(m)
        }
        msgs.append(["id": "m6", "sender_id": "u2", "content": "", "created_at": "2026-12-16T15:20:00.000Z", "kind": "voice",
                     "audio_url": "/api/uploads/demo.m4a", "audio_ms": 47000])
        msgs.append(["id": "m7", "sender_id": "u2", "content": "", "created_at": "2026-12-16T15:21:00.000Z", "kind": "file",
                     "file_url": "/api/uploads/demo.pdf", "file_name": "برنامج المجلس.pdf", "file_size": 482_000])
        msgs.append(["id": "m8", "sender_id": "me", "content": "وصل، بارك الله فيكم @يوسف الشامي", "created_at": "2026-12-16T15:30:00.000Z", "kind": "text"])
        return [
            "my_read_at": "2026-12-16T15:19:00.000Z",
            "conversation": ["id": threadId, "type": "room", "title": "الساحة العامة"],
            "members": people, "messages": msgs, "can_pin": false,
        ]
    }
}
