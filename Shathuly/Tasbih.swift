import SwiftUI
import UIKit

// MARK: - أورادُ المسبحة (يضعها المشرفون) — كـ`TasbihWirds.kt`

struct TasbihItem: Identifiable, Hashable {
    let id: String
    let title: String
    let target: Int
    /// "" في أيّ وقت، أو اسمُ صلاةٍ (fajr…isha وsunrise)، أو ساعةٌ "HH:mm".
    let at: String
    let awradId: String?

    static let maxTarget = 99_999

    static let times: [(String, String)] = [
        ("", "في أيّ وقت"),
        ("fajr", "بعد الفجر"),
        ("sunrise", "بعد الشروق"),
        ("dhuhr", "بعد الظهر"),
        ("asr", "بعد العصر"),
        ("maghrib", "بعد المغرب"),
        ("isha", "بعد العشاء"),
    ]

    static func isClock(_ at: String) -> Bool {
        at.range(of: "^([01]\\d|2[0-3]):[0-5]\\d$", options: .regularExpression) != nil
    }

    var atLabel: String {
        if TasbihItem.isClock(at) { return "من الساعة \(at)" }
        return TasbihItem.times.first { $0.0 == at }?.1 ?? "في أيّ وقت"
    }

    static func parseList(_ arr: [JSON]) -> [TasbihItem] {
        var out: [TasbihItem] = []
        var seen = Set<String>()
        for o in arr {
            if out.count >= 40 { break }
            let title = o.str("title")
                .replacingOccurrences(of: "\\s+", with: " ", options: .regularExpression)
                .trimmingCharacters(in: .whitespaces)
            if title.isEmpty { continue }
            let target = o.int("target")
            if target < 1 || target > maxTarget { continue }
            var id = o.str("id")
            if id.isEmpty || seen.contains(id) { id = UUID().uuidString.prefix(12).lowercased() }
            seen.insert(id)
            var at = o.str("at")
            if !(at.isEmpty || times.contains { $0.0 == at } || isClock(at)) { at = "" }
            let awrad = o.str("awrad_id")
            out.append(TasbihItem(id: id, title: String(title.prefix(80)), target: target, at: at, awradId: awrad.count == 36 ? awrad : nil))
        }
        return out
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

// MARK: - المسبحة

@MainActor
final class Tasbih: ObservableObject {
    @Published var open = false
    @Published private(set) var count = 0
    @Published private(set) var target = 33
    @Published private(set) var custom = 0
    @Published private(set) var day = TasbihDay.empty("")
    @Published private(set) var banner: (String, String)?
    @Published private(set) var lit = false
    @Published private(set) var bump = 0

    static let targets = [33, 100, 1000, 0]

    private weak var repo: Repo?
    private var pinned = false
    private var holdUntil = Date.distantPast
    private var pushTask: Task<Void, Never>?
    private var bannerTask: Task<Void, Never>?
    private var lastSync = Date.distantPast

    private let tapHaptic = UIImpactFeedbackGenerator(style: .rigid)

    func attach(_ repo: Repo) {
        self.repo = repo
        load()
    }

    // MARK: ما يُحسب

    private var snap: Snapshot? { repo?.snap }
    var today: String { Clock.today(snap?.tz ?? "") }

    /// أذكارُ اليوم — وما رُبط بوردٍ لا يظهر قبل يومه.
    var items: [TasbihItem] {
        guard let s = snap else { return [] }
        let byId = Dictionary(s.awrad.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        return s.tasbih.filter { i in
            guard let id = i.awradId, let w = byId[id] else { return true }
            return w.activeOn(today)
        }
    }

    var logs: [String: LogRow] { repo?.store.logsOn(today) ?? [:] }

    func isDone(_ i: TasbihItem) -> Bool {
        day.done.contains(i.id) || (i.awradId.map { logs[$0]?.done == true } ?? false)
    }

    func due(_ i: TasbihItem, now: Date = Clock.now()) -> Bool {
        if i.at.isEmpty { return true }
        guard let s = snap else { return true }
        if TasbihItem.isClock(i.at) {
            var cal = Calendar(identifier: .gregorian)
            cal.timeZone = Clock.zone(s.tz)
            let c = cal.dateComponents([.hour, .minute], from: now)
            let parts = i.at.split(separator: ":").compactMap { Int($0) }
            return (c.hour ?? 0) * 60 + (c.minute ?? 0) >= parts[0] * 60 + parts[1]
        }
        guard let d = s.prayers.first(where: { $0.date == today }) else { return true }
        let t: Date?
        switch i.at {
        case "fajr": t = d.fajr
        case "sunrise": t = d.sunrise
        case "dhuhr": t = d.dhuhr
        case "asr": t = d.asr
        case "maghrib": t = d.maghrib
        case "isha": t = d.isha
        default: t = nil
        }
        guard let t else { return true }
        return now >= t
    }

    var current: TasbihItem? {
        day.wird ? items.first { $0.id == day.cur } : nil
    }

    func wirdTitle(_ id: String?) -> String? {
        guard let id else { return nil }
        return snap?.awrad.first { $0.id == id }?.title
    }

    func nextLine(_ i: TasbihItem) -> String {
        "التالي «\(i.title)»" + (wirdTitle(i.awradId).map { " ويُعلَّم به «\($0)»" } ?? "")
    }

    var upcoming: TasbihItem? { items.first { !isDone($0) && !due($0) } }

    // MARK: الأفعال

    func show() {
        load()
        autoPick()
        open = true
        tapHaptic.prepare()
        sync()
    }

    /// يفتح المسبحةَ على ذكر وردٍ بعينه.
    func launch(_ awradId: String) {
        if let i = items.first(where: { $0.awradId == awradId }) {
            setMode("wird")
            choose(i)
        }
        show()
    }

    func close() {
        open = false
        sync()
    }

    func setMode(_ m: String) {
        day.mode = m
        autoPick()
        save()
    }

    func choose(_ i: TasbihItem) {
        pinned = isDone(i)
        day.cur = i.id
        save()
    }

    func setTarget(_ t: Int) {
        target = t
        save()
    }

    func setCustom(_ n: Int) {
        guard (1...TasbihItem.maxTarget).contains(n) else { return }
        custom = n
        target = n
        save()
    }

    func tap() {
        bump += 1
        if day.wird {
            tapWird()
            return
        }
        count += 1
        if target > 0 && count % target == 0 {
            buzzDone()
            flash()
        } else {
            tapHaptic.impactOccurred(intensity: 0.9)
        }
        save()
    }

    private func tapWird() {
        guard let s = snap, let item = current else { return }
        let n = day.count(item.id) + 1
        day.counts[item.id] = n
        queueSync()
        guard n >= item.target, !day.done.contains(item.id) else {
            tapHaptic.impactOccurred(intensity: 0.9)
            save()
            return
        }
        day.done.insert(item.id)
        buzzDone()
        flash()

        /* يُعلَّم الوردُ المربوطُ إذا تمّت أذكارُه كلُّها — كما يُعلّمه الأخُ بيده */
        var sub = ""
        if let id = item.awradId, logs[id]?.done != true {
            let title = s.awrad.first { $0.id == id }?.title ?? "الورد"
            let left = items.filter { $0.awradId == id && !day.done.contains($0.id) }.count
            if left == 0 {
                if let w = s.awrad.first(where: { $0.id == id }) {
                    repo?.toggle(w, date: today, done: true)
                }
                sub = "وعُلّم «\(title)» في الأوراد"
            } else {
                sub = "ويُعلَّم «\(title)» بتمام " + (left == 1 ? "ذكرٍ باقٍ" : "\(left) أذكارٍ باقية")
            }
        }
        let next = items.first { !isDone($0) && due($0) }
        say("تمّ «\(item.title)» ✓", [sub, next.map(nextLine) ?? ""].filter { !$0.isEmpty }.joined(separator: " — "))
        pinned = false
        holdUntil = Date().addingTimeInterval(1.5)
        save()
        Task { [weak self] in
            try? await Task.sleep(nanoseconds: 1_600_000_000)
            self?.autoPick()
        }
    }

    func reset() {
        if day.wird {
            guard let item = current else { return }
            day.counts[item.id] = nil
            day.done.remove(item.id)
            day.resets[item.id] = Int64(Clock.now().timeIntervalSince1970 * 1000)
            queueSync()
        } else {
            count = 0
        }
        UIImpactFeedbackGenerator(style: .heavy).impactOccurred()
        save()
    }

    /// يُختار الذكرُ الحاضرُ الذي لم يتمّ — ما لم يختر الأخُ غيرَه بيده.
    func autoPick() {
        guard snap != nil, day.wird, Date() >= holdUntil else { return }
        if let cur = current, !isDone(cur) || pinned { return }
        let next = items.first { !isDone($0) && due($0) }
        let id = next?.id ?? (current == nil ? nil : day.cur)
        guard let id, id != day.cur else { return }
        day.cur = id
        pinned = false
        save()
    }

    // MARK: الإظهار والاهتزاز

    private func say(_ title: String, _ sub: String) {
        banner = (title, sub)
        bannerTask?.cancel()
        bannerTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: 3_500_000_000)
            if !Task.isCancelled { self?.banner = nil }
        }
    }

    private func flash() {
        lit = true
        Task { [weak self] in
            try? await Task.sleep(nanoseconds: 600_000_000)
            self?.lit = false
        }
    }

    /// تمامُ الدورة: ثلاثُ نبضاتٍ آخرُها أطول — لا تُخلط بنبضة العدّ.
    private func buzzDone() {
        let heavy = UIImpactFeedbackGenerator(style: .heavy)
        heavy.prepare()
        heavy.impactOccurred(intensity: 1)
        Task {
            try? await Task.sleep(nanoseconds: 250_000_000)
            heavy.impactOccurred(intensity: 1)
            try? await Task.sleep(nanoseconds: 250_000_000)
            UINotificationFeedbackGenerator().notificationOccurred(.success)
        }
    }

    // MARK: الحفظ والجمع مع الموقع

    private let key = "tasbih_v1"
    private let dayKey = "tasbih_wird_v1"

    private func load() {
        let d = UserDefaults.standard
        if let p = d.string(forKey: key)?.split(separator: "|").map(String.init) {
            count = max(0, Int(p.first ?? "") ?? 0)
            if p.count > 1, let t = Int(p[1]), (0...TasbihItem.maxTarget).contains(t) { target = t }
            if p.count > 2, let c = Int(p[2]), (0...TasbihItem.maxTarget).contains(c) { custom = c }
        }
        var st = TasbihDay.empty(today)
        if let data = d.data(forKey: dayKey), let saved = try? JSONDecoder().decode(TasbihDay.self, from: data) {
            st = saved.date == today ? saved : TasbihDay.empty(today, mode: saved.mode)
        }
        day = st
    }

    private func save() {
        let d = UserDefaults.standard
        d.set("\(count)|\(target)|\(custom)", forKey: key)
        if let data = try? JSONEncoder().encode(day) { d.set(data, forKey: dayKey) }
    }

    private func queueSync() {
        pushTask?.cancel()
        pushTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: 1_500_000_000)
            if !Task.isCancelled { self?.sync() }
        }
    }

    func sync() {
        if Demo.on { return }
        if day.date != today { load() }
        lastSync = Date()
        let body = day.progress
        Task { [weak self] in
            let cookie = await Api.cookie()
            guard cookie != nil,
                  let res = try? await Api.call("POST", "/api/me/tasbih/progress", body: body, cookie: cookie),
                  let self
            else { return }
            var st = self.day
            if st.merge(res.obj("progress")) {
                self.day = st
                self.save()
                self.autoPick()
            }
        }
    }

    /// عند كلّ ظهورٍ لصفحة الأوراد — وما عُدّ في الموقع مرّةً في الدقيقة على الأكثر.
    func refresh() {
        if day.date != today { load() }
        autoPick()
        if Date().timeIntervalSince(lastSync) > 60 { sync() }
    }
}

// MARK: - الزرُّ العائم

struct TasbihButton: View {
    @EnvironmentObject private var tasbih: Tasbih
    @Environment(\.palette) private var p

    var body: some View {
        let n = tasbih.day.wird ? 0 : tasbih.count
        Button { tasbih.show() } label: {
            Text("📿")
                .font(.app(size: 24))
                .frame(width: 56, height: 56)
                .background(Circle().fill(p.primary))
                .shadow(color: .black.opacity(0.2), radius: 6, x: 0, y: 3)
                .overlay(alignment: .topTrailing) {
                    if n > 0 {
                        Text(n > 999 ? "999+" : "\(n)")
                            .font(.app(size: 10, weight: .bold))
                            .foregroundColor(.white)
                            .padding(.horizontal, 5)
                            .frame(minWidth: 20, minHeight: 20)
                            .background(Capsule().fill(p.gold500))
                            .offset(x: 4, y: -4)
                    }
                }
        }
        .buttonStyle(Pressable())
        .accessibilityLabel("المسبحة")
    }
}

// MARK: - الشاشة

struct TasbihScreen: View {
    @EnvironmentObject private var tasbih: Tasbih
    @EnvironmentObject private var repo: Repo
    @Environment(\.palette) private var p
    @State private var asking = false
    @State private var customText = ""

    var body: some View {
        let cur = tasbih.current
        let list = tasbih.day.wird ? tasbih.items : []
        VStack(spacing: 0) {
            header(cur: cur)
            tabs.padding(.top, 8)
            if tasbih.day.wird {
                if !list.isEmpty { strip(list, cur: cur).padding(.top, 12) }
            } else {
                chips.padding(.top, 12).padding(.horizontal, 16)
            }
            if !tasbih.day.wird || cur != nil {
                zone(cur: cur, list: list)
            } else {
                empty(list).frame(maxHeight: .infinity)
            }
        }
        .background(p.surface.ignoresSafeArea())
        .overlay(alignment: .top) {
            if let b = tasbih.banner {
                VStack(spacing: 2) {
                    Text(b.0).font(.app(size: 14, weight: .bold))
                    if !b.1.isEmpty { Text(b.1).font(.app(size: 12)).opacity(0.9) }
                }
                .foregroundColor(.white)
                .multilineTextAlignment(.center)
                .padding(.horizontal, 16)
                .padding(.vertical, 10)
                .background(RoundedRectangle(cornerRadius: 16).fill(p.primary).shadow(radius: 6))
                .padding(.top, 130)
                .padding(.horizontal, 24)
                .transition(.opacity)
                .allowsHitTesting(false)
            }
        }
        .animation(.easeOut(duration: 0.2), value: tasbih.banner?.0)
        .alert("عددُ التسبيح", isPresented: $asking) {
            TextField("70", text: $customText).keyboardType(.numberPad)
            Button("إلغاء", role: .cancel) {}
            Button("اعتماد") {
                if let n = Int(customText.trimmingCharacters(in: .whitespaces)) { tasbih.setCustom(n) }
            }
        } message: {
            Text("اكتب العددَ الذي تريد أن تبلغه — تهتزّ المسبحةُ اهتزازاً مميّزاً عند تمامه.")
        }
        .onAppear { tasbih.refresh() }
    }

    private func header(cur: TasbihItem?) -> some View {
        let canReset = tasbih.day.wird
            ? (cur.map { tasbih.day.count($0.id) > 0 || tasbih.day.done.contains($0.id) } ?? false)
            : tasbih.count > 0
        return HStack(spacing: 8) {
            Text("📿 المسبحة")
                .font(.app(size: 17, weight: .bold))
                .foregroundColor(p.b700)
            Spacer()
            Button { tasbih.reset() } label: {
                Text("↺ تصفير")
                    .font(.app(size: 14, weight: .bold))
                    .foregroundColor(Color(hex: 0xDC2626))
                    .padding(.horizontal, 12)
                    .padding(.vertical, 6)
            }
            .disabled(!canReset)
            .opacity(canReset ? 1 : 0.4)
            Button { tasbih.close() } label: {
                Image(systemName: "xmark")
                    .font(.app(size: 17, weight: .semibold))
                    .foregroundColor(p.b700)
                    .frame(width: 40, height: 40)
            }
            .accessibilityLabel("إغلاق")
        }
        .padding(.horizontal, 12)
        .padding(.top, 8)
    }

    private var tabs: some View {
        HStack(spacing: 8) {
            tab("عدّ حرّ", on: !tasbih.day.wird) { tasbih.setMode("free") }
            tab("📿 أورادي", on: tasbih.day.wird) { tasbih.setMode("wird") }
        }
    }

    private func tab(_ label: String, on: Bool, _ act: @escaping () -> Void) -> some View {
        Button(action: act) {
            Text(label)
                .font(.app(size: 14, weight: .bold))
                .foregroundColor(on ? .white : p.b600)
                .padding(.horizontal, 20)
                .padding(.vertical, 7)
                .background(Capsule().fill(on ? p.primary : p.b50))
        }
        .buttonStyle(Pressable())
    }

    private var chips: some View {
        let isCustom = tasbih.target > 0 && !Tasbih.targets.contains(tasbih.target)
        return HStack(spacing: 0) {
            ForEach(Tasbih.targets, id: \.self) { t in
                chip(t == 0 ? "∞" : "\(t)", on: tasbih.target == t) { tasbih.setTarget(t) }
            }
            chip(tasbih.custom > 0 ? "✎ \(tasbih.custom)" : "✎", on: isCustom) {
                customText = tasbih.custom > 0 ? "\(tasbih.custom)" : ""
                asking = true
            }
        }
        .padding(4)
        .background(RoundedRectangle(cornerRadius: 14).fill(p.b50))
    }

    private func chip(_ label: String, on: Bool, _ act: @escaping () -> Void) -> some View {
        Button(action: act) {
            Text(label)
                .font(.app(size: 14, weight: .bold))
                .foregroundColor(on ? p.b800 : p.b500)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 10)
                .background(RoundedRectangle(cornerRadius: 12).fill(on ? p.surface : .clear).shadow(color: on ? .black.opacity(0.08) : .clear, radius: 2))
        }
        .buttonStyle(.plain)
    }

    private func strip(_ list: [TasbihItem], cur: TasbihItem?) -> some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 6) {
                ForEach(list) { i in
                    let on = cur?.id == i.id
                    let d = tasbih.isDone(i)
                    let later = !d && !tasbih.due(i)
                    let n = tasbih.day.count(i.id)
                    Button { tasbih.choose(i) } label: {
                        HStack(spacing: 6) {
                            Text(i.title)
                                .font(.app(size: 12, weight: .bold))
                                .foregroundColor(on ? .white : d ? p.b400 : p.b700)
                                .lineLimit(1)
                                .frame(maxWidth: 144)
                                .fixedSize()
                            Text(d ? "✓" : later ? "⏱" : n > 0 ? "\(n)/\(i.target)" : "\(i.target)")
                                .font(.app(size: 12, weight: .bold))
                                .foregroundColor(on ? .white.opacity(0.8) : p.b400)
                        }
                        .padding(.horizontal, 12)
                        .padding(.vertical, 8)
                        .background(RoundedRectangle(cornerRadius: 12).fill(on ? p.primary : d ? p.b50 : p.surface))
                        .overlay(RoundedRectangle(cornerRadius: 12).stroke(on ? p.primary : p.b100, lineWidth: 1))
                    }
                    .buttonStyle(Pressable())
                }
            }
            .padding(.horizontal, 16)
        }
    }

    private func zone(cur: TasbihItem?, list: [TasbihItem]) -> some View {
        GeometryReader { geo in
            let small = cur != nil
            let side = max(160, min(geo.size.width * (small ? 0.7 : 0.78), geo.size.height * (small ? 0.55 : 0.62)))
            VStack(spacing: 10) {
                Spacer(minLength: 0)
                if let cur {
                    Text(cur.title)
                        .font(.app(size: 21, weight: .bold))
                        .foregroundColor(p.b800)
                        .multilineTextAlignment(.center)
                        .lineLimit(2)
                    (Text(cur.atLabel) + Text(tasbih.wirdTitle(cur.awradId).map { " · يُعلَّم به «\($0)»" } ?? "").foregroundColor(p.gold600))
                        .font(.app(size: 12))
                        .foregroundColor(p.b500)
                        .multilineTextAlignment(.center)
                }
                dial(cur: cur, side: side)
                    .scaleEffect(1)
                totalLine(cur: cur, list: list)
                Text("انقر في أيّ مكانٍ من هذه المساحة للعدّ")
                    .font(.app(size: 12))
                    .foregroundColor(p.b300)
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 24)
            .frame(width: geo.size.width, height: geo.size.height)
            .contentShape(Rectangle())
            .onTapGesture { tasbih.tap() }
        }
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isButton)
        .accessibilityAction { tasbih.tap() }
    }

    private func dial(cur: TasbihItem?, side: CGFloat) -> some View {
        let shown: Int
        let target: Int
        var label: String? = nil
        var done = false
        if let cur {
            shown = tasbih.day.count(cur.id)
            target = cur.target
            done = tasbih.isDone(cur)
            if done { label = "تمّ ✓" }
        } else {
            let t = tasbih.target, c = tasbih.count
            let inRound = t > 0 ? c % t : c
            let full = t > 0 && c > 0 && inRound == 0
            shown = full ? t : inRound
            target = t
        }
        let r = side / 2
        return ZStack {
            Circle().fill(tasbih.lit ? p.gold500.opacity(0.25) : p.b50)
            if target > 0 {
                Circle()
                    .stroke(p.b100, lineWidth: r * 4 / 64)
                    .padding(r * 6 / 64)
                Circle()
                    .trim(from: 0, to: done ? 1 : CGFloat(min(shown, target)) / CGFloat(target))
                    .stroke(tasbih.lit || done ? p.gold500 : p.primary, style: StrokeStyle(lineWidth: r * 4 / 64, lineCap: .round))
                    .rotationEffect(.degrees(-90))
                    .padding(r * 6 / 64)
                    .animation(.easeOut(duration: 0.15), value: shown)
            }
            VStack(spacing: 12) {
                Text("\(shown)")
                    .font(.display(size: side * (cur != nil ? 0.24 : 0.26), weight: .bold))
                    .foregroundColor(p.b800)
                    .minimumScaleFactor(0.4)
                    .lineLimit(1)
                Text(label ?? (target > 0 ? "من \(target)" : "بلا حدّ"))
                    .font(.app(size: 14))
                    .foregroundColor(p.b400)
            }
        }
        .frame(width: side, height: side)
        .scaleEffect(tasbih.bump % 2 == 0 ? 1 : 0.985)
        .animation(.easeOut(duration: 0.12), value: tasbih.bump)
    }

    @ViewBuilder
    private func totalLine(cur: TasbihItem?, list: [TasbihItem]) -> some View {
        if cur != nil {
            Text("\(list.filter { tasbih.isDone($0) }.count) من \(list.count) أورادٍ اليوم")
                .font(.app(size: 12))
                .foregroundColor(p.b500)
        } else {
            let t = tasbih.target, c = tasbih.count
            let full = t > 0 && c > 0 && c % t == 0
            let round = t > 0 ? (c - (full ? 1 : 0)) / t + 1 : 0
            (Text(t > 0 && round > 1 ? "الدورة \(round) · " : "").bold() + Text("المجموع ") + Text("\(c)").bold())
                .font(.app(size: 14))
                .foregroundColor(p.b500)
        }
    }

    @ViewBuilder
    private func empty(_ list: [TasbihItem]) -> some View {
        VStack(spacing: 12) {
            if list.isEmpty {
                Text("لم تُضَف أورادٌ للمسبحة بعد")
                    .font(.app(size: 18, weight: .bold)).foregroundColor(p.b700)
                Text("يضعها المشرفون، فتظهر هنا بأعدادها وأوقاتها.")
                    .font(.app(size: 14)).foregroundColor(p.b500)
            } else if list.allSatisfy({ tasbih.isDone($0) }) {
                Text("✓").font(.app(size: 36)).foregroundColor(p.b800)
                Text("أتممت أوراد المسبحة اليوم")
                    .font(.app(size: 18, weight: .bold)).foregroundColor(p.b700)
                Text("بارك الله فيك").font(.app(size: 14)).foregroundColor(p.b500)
            } else {
                Text("لم يحضر وقتُ وردٍ بعد")
                    .font(.app(size: 18, weight: .bold)).foregroundColor(p.b700)
                if let up = tasbih.upcoming {
                    Text("\(tasbih.nextLine(up)) — \(up.atLabel)")
                        .font(.app(size: 14)).foregroundColor(p.b500)
                }
                Text("ويمكنك اختيارُ أيّ وردٍ من الأعلى")
                    .font(.app(size: 12)).foregroundColor(p.b300)
            }
        }
        .multilineTextAlignment(.center)
        .padding(.horizontal, 24)
    }
}
