import Foundation

/// الوقتُ والتاريخ — كما في `Clock.kt`. والتواريخُ نصوصٌ `yyyy-MM-dd` بمنطقة العضو
/// كما يرسلها الخادم، فلا يختلف يومٌ بين الجهاز والموقع.
enum Clock {

    /// فرقُ ساعة الجهاز عن ساعة الخادم — يُحفظ من كلّ نداء إقلاع.
    static var skew: TimeInterval = UserDefaults.standard.double(forKey: "clock.skew") {
        didSet { UserDefaults.standard.set(skew, forKey: "clock.skew") }
    }

    static func now() -> Date { Date().addingTimeInterval(skew) }

    static let arDays = ["الأحد", "الإثنين", "الثلاثاء", "الأربعاء", "الخميس", "الجمعة", "السبت"]

    static func zone(_ tz: String) -> TimeZone {
        (tz.isEmpty ? nil : TimeZone(identifier: tz)) ?? .current
    }

    private static let utc: Calendar = {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = TimeZone(identifier: "UTC")!
        return c
    }()

    static func today(_ tz: String) -> String {
        let f = DateFormatter()
        f.calendar = Calendar(identifier: .gregorian)
        f.locale = Locale(identifier: "en_US_POSIX")
        f.timeZone = zone(tz)
        f.dateFormat = "yyyy-MM-dd"
        return f.string(from: now())
    }

    static func parts(_ date: String) -> (Int, Int, Int)? {
        let bits = date.split(separator: "-").compactMap { Int($0) }
        guard bits.count == 3 else { return nil }
        return (bits[0], bits[1], bits[2])
    }

    private static func noon(_ date: String) -> Date? {
        guard let (y, m, d) = parts(date) else { return nil }
        return utc.date(from: DateComponents(year: y, month: m, day: d, hour: 12))
    }

    /// يومٌ قبلُ أو بعد — بحسابٍ تقويميّ.
    static func shift(_ date: String, _ days: Int) -> String {
        guard let at = noon(date), let moved = utc.date(byAdding: .day, value: days, to: at) else { return date }
        let c = utc.dateComponents([.year, .month, .day], from: moved)
        return String(format: "%04d-%02d-%02d", c.year ?? 0, c.month ?? 0, c.day ?? 0)
    }

    /// صفرٌ للأحد … ستّةٌ للسبت.
    static func weekday(_ date: String) -> Int {
        guard let at = noon(date) else { return -1 }
        return utc.component(.weekday, from: at) - 1
    }

    /// «الإثنين 15/12/2026» — كما في الموقع.
    static func pretty(_ date: String) -> String {
        guard let (y, m, d) = parts(date) else { return date }
        let dow = weekday(date)
        let name = (0...6).contains(dow) ? arDays[dow] : ""
        return "\(name) \(d)/\(m)/\(y)"
    }

    private static let isoFrac: ISO8601DateFormatter = {
        let f = ISO8601DateFormatter()
        f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return f
    }()

    private static let isoPlain: ISO8601DateFormatter = {
        let f = ISO8601DateFormatter()
        f.formatOptions = [.withInternetDateTime]
        return f
    }()

    /// ختمُ الوقت الذي يُكتب على كلّ تعليم — بساعة الخادم.
    static func stamp(_ d: Date = now()) -> String { isoFrac.string(from: d) }

    static func parse(_ s: String) -> Date? {
        if s.isEmpty { return nil }
        return isoFrac.date(from: s) ?? isoPlain.date(from: s)
    }

    /// «٥:٠٦ ص» بمنطقة العضو.
    static func clock(_ d: Date, tz: String) -> String {
        let f = DateFormatter()
        f.locale = Locale(identifier: "ar")
        f.timeZone = zone(tz)
        f.dateFormat = "h:mm a"
        return f.string(from: d)
    }

    /// «03:41 م» بأرقامٍ لاتينيّة — لساعة التحيّة كالموقع.
    static func latinClock(_ d: Date, tz: String) -> String {
        let f = DateFormatter()
        f.locale = Locale(identifier: "ar@numbers=latn")
        f.timeZone = zone(tz)
        f.dateFormat = "hh:mm a"
        return f.string(from: d)
    }

    /// العدُّ التنازليّ إلى الصلاة.
    static func countdown(_ seconds: TimeInterval) -> String {
        let total = max(0, Int(seconds))
        let h = total / 3600, m = (total % 3600) / 60, s = total % 60
        let two = { (n: Int) in n < 10 ? "0\(n)" : "\(n)" }
        return h > 0 ? "\(h):\(two(m)):\(two(s))" : "\(m):\(two(s))"
    }

    /// «قبل ٣ دقائق».
    static func ago(_ d: Date?) -> String {
        guard let d else { return "—" }
        let diff = now().timeIntervalSince(d)
        if diff < 60 { return "الآن" }
        let m = Int(diff / 60)
        if m < 60 { return "قبل \(m) دقيقة" }
        let h = m / 60
        if h < 24 { return "قبل \(h) ساعة" }
        return "قبل \(h / 24) يوماً"
    }

    /// «بعد ٣ أيّام» — لموعد إغلاق الاستبيان.
    static func until(_ d: Date) -> String {
        let diff = d.timeIntervalSince(now())
        if diff <= 0 { return "الآن" }
        let m = Int(diff / 60)
        if m < 60 { return "بعد \(max(1, m)) دقيقة" }
        let h = m / 60
        if h < 24 { return "بعد \(h) ساعة" }
        return "بعد \(h / 24) يوماً"
    }
}

/// التاريخُ الهجريّ بتقويم أمّ القرى — كما في `Hijri.kt`.
enum Hijri {
    static let months = [
        "محرّم", "صفر", "ربيع الأوّل", "ربيع الآخر", "جمادى الأولى", "جمادى الآخرة",
        "رجب", "شعبان", "رمضان", "شوّال", "ذو القعدة", "ذو الحجّة",
    ]

    static func text(_ date: String, offset: Int = 0) -> String {
        guard let (y, m, d) = Clock.parts(date) else { return "" }
        var greg = Calendar(identifier: .gregorian)
        greg.timeZone = TimeZone(identifier: "UTC")!
        guard let civil = greg.date(from: DateComponents(year: y, month: m, day: d, hour: 12)) else { return "" }
        let shift = (-2...2).contains(offset) ? offset : 0
        let at = civil.addingTimeInterval(TimeInterval(shift * 86_400))
        var cal = Calendar(identifier: .islamicUmmAlQura)
        cal.timeZone = TimeZone(identifier: "UTC")!
        let c = cal.dateComponents([.year, .month, .day], from: at)
        guard let mo = c.month, (1...12).contains(mo), let day = c.day, let year = c.year else { return "" }
        return "\(day) \(months[mo - 1]) \(year) هـ"
    }
}
