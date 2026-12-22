import Foundation

/// ما يشترك فيه التطبيقُ وأدواتُ الشاشة الرئيسيّة.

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

/// حالُ «أورادي» اليوم — تُحفظ في الجهاز وتُجمع مع الموقع.
struct TasbihDay: Codable {
    var date: String
    var mode: String
    var cur: String?
    var counts: [String: Int]
    var done: Set<String>
    /// لحظةُ آخر تصفيرٍ لكلّ ذكر (ملّي ثانية) — فلا يُعيد الجمعُ ما صُفّر.
    var resets: [String: Int64]

    var wird: Bool { mode == "wird" }
    func count(_ id: String) -> Int { counts[id] ?? 0 }

    static func empty(_ date: String, mode: String = "free") -> TasbihDay {
        TasbihDay(date: date, mode: mode, cur: nil, counts: [:], done: [], resets: [:])
    }

    /// ما يُرسل إلى الموقع (`/api/me/tasbih/progress`).
    var progress: JSON {
        var items: JSON = [:]
        for id in Set(counts.keys).union(done).union(resets.keys) {
            items[id] = ["c": counts[id] ?? 0, "d": done.contains(id), "r": resets[id] ?? 0] as JSON
        }
        return ["day": date, "items": items]
    }

    /// يُجمع ما عُدّ في الموقع أو جهازٍ آخر — والأكثرُ يغلب، والتصفيرُ الأحدثُ يغلب.
    mutating func merge(_ remote: JSON?) -> Bool {
        guard let remote, remote.str("day") == date, let items = remote.obj("items") else { return false }
        var changed = false
        for (id, v) in items {
            guard let m = v as? JSON else { continue }
            let c = max(0, m.int("c"))
            let d = m.bool("d")
            let r = Int64((m["r"] as? NSNumber)?.int64Value ?? 0)
            let mine = resets[id] ?? 0
            if r > mine {
                resets[id] = r
                counts[id] = c > 0 ? c : nil
                if d { done.insert(id) } else { done.remove(id) }
                changed = true
            } else if r == mine {
                if c > count(id) { counts[id] = c; changed = true }
                if d && !done.contains(id) { done.insert(id); changed = true }
            }
        }
        return changed
    }
}
