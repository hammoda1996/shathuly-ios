import Foundation

/// قاعدةُ الجهاز — كـ`Store.kt` في أندرويد لكن بملفّاتٍ صغيرة:
///
/// - آخرُ جوابٍ لنداء الإقلاع وللرئيسيّة: فيُفتح التطبيقُ بلا شبكةٍ على ما كان.
/// - سجلُّ التعليم: ما عُلّم في الجهاز يُكتب هنا في الحال بعلامة «لم يُرسل»،
///   ثمّ يُرسل عند أوّل شبكة. فلا يُقال للأخ «حاول مرّةً أخرى».
final class Store {
    private let dir: URL
    private var logs: [String: LogRow] = [:]

    init() {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first!
        dir = base.appendingPathComponent("shathuly", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        if let data = try? Data(contentsOf: file("logs.json")),
           let rows = try? JSONDecoder().decode([LogRow].self, from: data) {
            for r in rows { logs[r.key] = r }
        }
    }

    private func file(_ name: String) -> URL { dir.appendingPathComponent(name) }

    // MARK: - الأجوبةُ المحفوظة

    func saveDoc(_ name: String, _ data: Data) {
        try? data.write(to: file(name + ".json"), options: .atomic)
        UserDefaults.standard.set(Date().timeIntervalSince1970, forKey: "doc.\(name).at")
    }

    func doc(_ name: String) -> (Data, Date)? {
        guard let data = try? Data(contentsOf: file(name + ".json")) else { return nil }
        let at = UserDefaults.standard.double(forKey: "doc.\(name).at")
        return (data, Date(timeIntervalSince1970: at))
    }

    /// عند الخروج من الحساب — لا يبقى شيءٌ لصاحبه في الجهاز.
    func wipe() {
        logs = [:]
        Keep.wipe()
        try? FileManager.default.removeItem(at: dir)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    }

    // MARK: - السجلّ

    private func persist() {
        let rows = Array(logs.values)
        if let data = try? JSONEncoder().encode(rows) {
            try? data.write(to: file("logs.json"), options: .atomic)
        }
    }

    func write(_ row: LogRow) {
        logs[row.key] = row
        persist()
    }

    /// يُدمج ما نزل من الخادم — إلّا ما عُلّم في الجهاز بعده ولم يُرسل بعد.
    func merge(_ rows: [LogRow]) {
        if rows.isEmpty { return }
        for r in rows {
            if let mine = logs[r.key], mine.dirty, mine.updatedAt > r.updatedAt { continue }
            var clean = r
            clean.dirty = false
            logs[r.key] = clean
        }
        persist()
    }

    func logsOn(_ date: String) -> [String: LogRow] {
        var out: [String: LogRow] = [:]
        for r in logs.values where r.date == date { out[r.awradId] = r }
        return out
    }

    /// عددُ ما أُنجز في كلّ يوم — من أوراد الشيخ القائمة وحدها.
    func doneByDate(_ active: Set<String>) -> [String: Int] {
        var out: [String: Int] = [:]
        for r in logs.values where r.done && active.contains(r.awradId) {
            out[r.date, default: 0] += 1
        }
        return out
    }

    func pending() -> [LogRow] { logs.values.filter(\.dirty) }

    var pendingCount: Int { logs.values.filter(\.dirty).count }

    /// تُمحى علامةُ «لم يُرسل» عمّا أُرسل — ما لم يُعلَّم ثانيةً في أثناء الإرسال.
    func clearDirty(_ sent: [LogRow]) {
        for s in sent {
            if var cur = logs[s.key], cur.updatedAt == s.updatedAt {
                cur.dirty = false
                logs[s.key] = cur
            }
        }
        persist()
    }
}
