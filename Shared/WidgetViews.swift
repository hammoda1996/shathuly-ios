import AppIntents
import SwiftUI

// MARK: - أفعالُ الأزرار (من آيفون ١٧؛ وقبله تفتح اللمسةُ التطبيق)

@available(iOS 17.0, *)
struct ToggleWirdIntent: AppIntent {
    static var title: LocalizedStringResource = "تعليم ورد"
    static var isDiscoverable = false

    @Parameter(title: "الورد") var wird: String
    @Parameter(title: "اليوم") var date: String

    init() {}
    init(wird: String, date: String) {
        self.wird = wird
        self.date = date
    }

    func perform() async throws -> some IntentResult {
        WidgetActions.toggle(wird, date)
        WidgetPush.later(0.5)
        return .result()
    }
}

@available(iOS 17.0, *)
struct TasbihTapIntent: AppIntent {
    static var title: LocalizedStringResource = "تسبيحة"
    static var isDiscoverable = false

    func perform() async throws -> some IntentResult {
        if WidgetActions.tap() { WidgetPush.later(2.5) }
        return .result()
    }
}

@available(iOS 17.0, *)
struct TasbihResetIntent: AppIntent {
    static var title: LocalizedStringResource = "تصفير المسبحة"
    static var isDiscoverable = false

    func perform() async throws -> some IntentResult {
        WidgetActions.reset()
        if Shelf.day?.wird == true { WidgetPush.later(2.5) }
        return .result()
    }
}

/// زرٌّ يعمل في مكانه من آيفون ١٧، وقبله رسمٌ تفتح لمستُه التطبيق.
struct WidgetTap<L: View>: View {
    enum Act { case wird(String, String), tap, reset }
    let act: Act
    @ViewBuilder let label: () -> L

    var body: some View {
        if #available(iOS 17.0, *) {
            switch act {
            case .wird(let id, let date): Button(intent: ToggleWirdIntent(wird: id, date: date), label: label).buttonStyle(.plain)
            case .tap: Button(intent: TasbihTapIntent(), label: label).buttonStyle(.plain)
            case .reset: Button(intent: TasbihResetIntent(), label: label).buttonStyle(.plain)
            }
        } else {
            label()
        }
    }
}

enum WidgetLinks {
    static func url(_ path: String) -> URL { URL(string: "shathuly://open" + path)! }
}

/// أداةُ مقاسِها: صغيرةٌ ووسطى وكبيرة.
enum WidgetRoom { case small, medium, large }

private func share(_ part: Int, _ all: Int) -> Double { all > 0 ? Double(part) / Double(all) : 0 }

// MARK: - أورادُ اليوم

struct AwradFace: View {
    let data: WidgetData?
    let now: Date
    let room: WidgetRoom
    let dark: Bool

    private var p: Palette { Palette(dark: dark) }

    var body: some View {
        let date = data?.today(now) ?? ""
        let list = data?.wirds(date) ?? []
        let done = Set(list.filter { data?.isDone($0.id, date) == true }.map(\.id))
        VStack(spacing: 0) {
            HStack(spacing: 6) {
                Text("أوراد اليوم").font(.app(size: 13, weight: .bold)).foregroundColor(p.b700)
                Spacer(minLength: 4)
                if !list.isEmpty {
                    Text(done.count == list.count ? "أتممتها ✓" : "\(done.count) من \(list.count)")
                        .font(.app(size: 12, weight: .bold)).foregroundColor(p.b400)
                }
            }
            .lineLimit(1)
            if list.isEmpty {
                Text(data == nil ? "افتح التطبيق وسجّل دخولك لتظهر أورادك" : "لا أوراد مقرّرة اليوم")
                    .font(.app(size: 12)).foregroundColor(p.b400).multilineTextAlignment(.center)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                Track(value: share(done.count, list.count), fill: p.primary, rest: p.b100, height: 5).padding(.top, 7).padding(.bottom, 5)
                rows(list, done, date)
            }
        }
    }

    /// ما اتّسعت له الأداة: على ترتيبه إن وسعته كلَّه، وإلّا فما لم يتمّ أوّلاً.
    private func rows(_ list: [WidgetData.Wird], _ done: Set<String>, _ date: String) -> some View {
        let columns = room == .large ? 1 : 2
        let lines = room == .large ? 7 : 3
        let fit = columns * lines
        let over = list.count > fit
        let sorted = over ? list.filter { !done.contains($0.id) } + list.filter { done.contains($0.id) } : list
        let shown = Array(sorted.prefix(fit))
        return VStack(spacing: 0) {
            ForEach(0..<lines, id: \.self) { line in
                HStack(spacing: 10) {
                    ForEach(0..<columns, id: \.self) { col in
                        let i = line * columns + col
                        if i < shown.count { row(shown[i], done.contains(shown[i].id), date) } else { Color.clear }
                    }
                }
                .frame(maxHeight: .infinity)
            }
            if over && room == .large {
                Text("و\(list.count - fit) غيرُها في التطبيق").font(.app(size: 10.5)).foregroundColor(p.b400)
            }
        }
    }

    private func row(_ w: WidgetData.Wird, _ on: Bool, _ date: String) -> some View {
        WidgetTap(act: .wird(w.id, date)) {
            HStack(spacing: 8) {
                RoundedRectangle(cornerRadius: 6, style: .continuous)
                    .fill(on ? p.primary : .clear)
                    .overlay(RoundedRectangle(cornerRadius: 6, style: .continuous).stroke(on ? p.primary : p.b400, lineWidth: 1.6))
                    .overlay { if on { Image(systemName: "checkmark").font(.system(size: 11, weight: .bold)).foregroundColor(.white) } }
                    .frame(width: 20, height: 20)
                VStack(alignment: .leading, spacing: 1) {
                    Text(w.title).font(.app(size: room == .large ? 13.5 : 12.5, weight: on ? .regular : .bold))
                        .foregroundColor(on ? p.b400 : p.b800)
                    if room == .large && !w.sub.isEmpty { Text(w.sub).font(.app(size: 11)).foregroundColor(p.b400) }
                }
                .lineLimit(1)
                Spacer(minLength: 0)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .contentShape(Rectangle())
        }
        .accessibilityLabel(w.title + (on ? " — تمّ" : " — لم يتمّ"))
    }
}

// MARK: - مواقيتُ الصلاة

struct PrayerFace: View {
    let data: WidgetData?
    let now: Date
    let room: WidgetRoom
    let dark: Bool

    private var p: Palette { Palette(dark: dark) }

    /// ليلٌ من المغرب إلى الفجر — وبه يتلوّن ما وراء الأداة.
    static func night(_ data: WidgetData?, _ now: Date) -> Bool {
        guard let d = data, let day = d.prayers.first(where: { $0.date == d.today(now) }), let fajr = day.times[0], let maghrib = day.times[4] else { return false }
        let at = d.server(now)
        return at < fajr || at >= maghrib
    }

    static func next(_ d: WidgetData, _ now: Date) -> (String, Date)? {
        let at = d.server(now)
        for day in d.prayers {
            for i in [0, 2, 3, 4, 5] {
                if let t = day.times[i], t > at { return (WidgetData.Day.names[i], d.device(t)) }
            }
        }
        return nil
    }

    var body: some View {
        if let d = data, let day = d.prayers.first(where: { $0.date == d.today(now) }) {
            let night = Self.night(d, now)
            let next = Self.next(d, now)
            if room == .small { small(d, day, night, next) } else { wide(d, day, night, next) }
        } else {
            Text(data == nil ? "افتح التطبيق وسجّل دخولك لتظهر المواقيت"
                 : data?.prayers.isEmpty == true ? "اختر مدينتك في إعدادات الصلاة لتظهر المواقيت" : "افتح التطبيق لتتجدّد المواقيت")
                .font(.app(size: 12)).foregroundColor(p.b400).multilineTextAlignment(.center)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }

    private func strong(_ n: Bool) -> Color { n ? Color(hex: 0xF3F8F6) : p.b800 }
    private func dim(_ n: Bool) -> Color { n ? .white.opacity(0.7) : p.b400 }

    /// الطقسُ يُعرض ما دام حديثاً — فالأداةُ تبقى أيّاماً بلا فتح التطبيق.
    private func place(_ d: WidgetData) -> String {
        let fresh = now.timeIntervalSince(d.at) < 3 * 3600
        return [d.place, fresh ? d.weather : ""].filter { !$0.isEmpty }.joined(separator: " · ")
    }

    private func count(_ next: (String, Date), _ night: Bool, _ size: CGFloat) -> some View {
        Text(timerInterval: min(now, next.1)...next.1, countsDown: true)
            .font(.system(size: size, weight: .bold, design: .rounded).monospacedDigit())
            .foregroundColor(night ? Color(hex: 0xE8CEA0) : p.gold600)
            .environment(\.locale, Locale(identifier: "ar@numbers=latn"))
            .lineLimit(1).minimumScaleFactor(0.7)
    }

    private func current(_ d: WidgetData, _ day: WidgetData.Day) -> Int {
        let at = d.server(now)
        return [0, 2, 3, 4, 5].last { i in day.times[i].map { $0 <= at } ?? false } ?? -1
    }

    private func wide(_ d: WidgetData, _ day: WidgetData.Day, _ night: Bool, _ next: (String, Date)?) -> some View {
        let cur = current(d, day)
        return VStack(spacing: 0) {
            HStack(spacing: 8) {
                Text("أوقات الصلاة").font(.app(size: 14, weight: .bold)).foregroundColor(strong(night))
                Spacer(minLength: 4)
                Text(place(d)).font(.app(size: 11)).foregroundColor(dim(night))
            }
            .lineLimit(1)
            Spacer(minLength: 6)
            HStack(spacing: 0) {
                ForEach(0..<6, id: \.self) { i in cell(d, day, i, on: i == cur, night) }
            }
            Spacer(minLength: 6)
            if let next {
                Rectangle().fill(night ? Color.white.opacity(0.2) : p.b100).frame(height: 1)
                HStack {
                    Text("\(next.0) بعد").font(.app(size: 12)).foregroundColor(dim(night))
                    Spacer(minLength: 8)
                    count(next, night, 15).multilineTextAlignment(.trailing).frame(maxWidth: 100, alignment: .trailing)
                }
                .padding(.top, 8)
            }
            if day.estimated {
                Text("الفجرُ والعشاءُ تقديراً — لطول النهار في بلدك").font(.app(size: 10)).foregroundColor(dim(night)).lineLimit(1).padding(.top, 4)
            }
        }
    }

    private func cell(_ d: WidgetData, _ day: WidgetData.Day, _ i: Int, on: Bool, _ night: Bool) -> some View {
        VStack(spacing: 3) {
            Text(WidgetData.Day.names[i]).font(.app(size: 11)).foregroundColor(on ? strong(night) : dim(night))
            Text(day.times[i].map { Clock.clock($0, tz: d.tz) } ?? "—").font(.app(size: 11.5, weight: .bold))
                .foregroundColor(on ? strong(night) : i == 1 ? dim(night) : night ? .white.opacity(0.85) : p.b600)
        }
        .lineLimit(1).minimumScaleFactor(0.7)
        .frame(maxWidth: .infinity).padding(.vertical, 6).padding(.horizontal, 1)
        .background {
            if on {
                RoundedRectangle(cornerRadius: 12, style: .continuous).fill(night ? Color.white.opacity(0.15) : p.surface)
                    .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).stroke(night ? Color.white.opacity(0.25) : p.gold500.opacity(0.4), lineWidth: 1))
            }
        }
        .accessibilityElement(children: .combine)
    }

    private func small(_ d: WidgetData, _ day: WidgetData.Day, _ night: Bool, _ next: (String, Date)?) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(d.place.isEmpty ? "أوقات الصلاة" : d.place).font(.app(size: 11)).foregroundColor(dim(night)).lineLimit(1)
            Spacer(minLength: 0)
            if let next {
                Text(next.0).font(.app(size: 22, weight: .bold)).foregroundColor(strong(night))
                Text(Clock.clock(d.server(next.1), tz: d.tz)).font(.app(size: 14, weight: .medium)).foregroundColor(strong(night))
                Spacer(minLength: 0)
                Text("بعد").font(.app(size: 11)).foregroundColor(dim(night))
                count(next, night, 20)
            } else {
                Text("افتح التطبيق لتتجدّد المواقيت").font(.app(size: 12)).foregroundColor(dim(night))
                Spacer(minLength: 0)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
    }
}

/// ما وراء أداة المواقيت: رمليٌّ إلى لون البطاقة نهاراً، وأخضرُ الملتقى المظلمُ وهلالٌ ليلاً.
struct PrayerSky: View {
    let night: Bool
    let dark: Bool

    var body: some View {
        let p = Palette(dark: dark)
        ZStack(alignment: .topLeading) {
            LinearGradient(colors: night ? [Color(hex: 0x0E2B26), Color(hex: 0x17453C)] : [p.sand100, p.surface], startPoint: .top, endPoint: .bottom)
            Image(systemName: night ? "moon.fill" : "sun.max.fill")
                .font(.system(size: 64))
                .foregroundColor(night ? .white.opacity(0.07) : p.gold500.opacity(dark ? 0.08 : 0.13))
                .offset(x: -14, y: -12)
        }
        .environment(\.layoutDirection, .leftToRight)
    }
}

// MARK: - المسبحة

struct TasbihFace: View {
    let data: WidgetData?
    let now: Date
    let armed: Bool
    let dark: Bool

    private var p: Palette { Palette(dark: dark) }

    private struct Show {
        var title = "المسبحة", wird = "", big = "", of = ""
        var part = 0, all = 0
    }

    private var show: Show {
        guard let d = data, Shelf.day?.wird == true else {
            let (count, target) = Shelf.free
            let inRound = target > 0 ? count % target : count
            let full = target > 0 && count > 0 && inRound == 0
            let shown = full ? target : inRound
            let round = target > 0 ? (count - (full ? 1 : 0)) / target + 1 : 0
            return Show(big: "\(shown)", of: target <= 0 ? "بلا حدّ" : round > 1 ? "من \(target) · الدورة \(round)" : "من \(target)", part: shown, all: target)
        }
        let st = d.state(now)
        let items = d.items(st.date)
        guard let i = items.first(where: { $0.id == st.cur }) ?? d.next(st, now) else {
            return Show(title: "أورادي", big: "—", of: items.isEmpty ? "أضف أورادك من المسبحة"
                        : items.allSatisfy { d.isDone($0, st) } ? "أتممت أورادك اليوم ✓" : "لم يحضر وقتُ وردٍ بعد")
        }
        let done = d.isDone(i, st), n = st.count(i.id)
        return Show(title: "أورادي", wird: i.title, big: "\(n)", of: done ? "تمّ ✓" : "من \(i.target)", part: done ? i.target : min(n, i.target), all: i.target)
    }

    var body: some View {
        let s = show
        VStack(spacing: 4) {
            HStack(spacing: 4) {
                Text(s.title).font(.app(size: 12, weight: .bold)).foregroundColor(p.b700).lineLimit(1)
                Spacer(minLength: 2)
                WidgetTap(act: .reset) {
                    Group {
                        if armed { Text("تأكيد؟").font(.app(size: 11, weight: .bold)) } else { Image(systemName: "arrow.counterclockwise").font(.system(size: 13, weight: .semibold)) }
                    }
                    .foregroundColor(armed ? p.errFg : p.b400)
                    .padding(.horizontal, 8).frame(minWidth: 32, minHeight: 28)
                    .background(RoundedRectangle(cornerRadius: 9, style: .continuous).fill(armed ? p.errBg : p.b50))
                }
                .accessibilityLabel(armed ? "تأكيد التصفير" : "تصفير العدّ")
            }
            WidgetTap(act: .tap) {
                VStack(spacing: 2) {
                    if !s.wird.isEmpty {
                        Text(s.wird).font(.app(size: 14, weight: .bold)).foregroundColor(p.b800)
                            .lineLimit(2).minimumScaleFactor(0.7).multilineTextAlignment(.center)
                    }
                    Text(s.big).font(.app(size: 46, weight: .bold)).foregroundColor(p.b800)
                        .lineLimit(1).minimumScaleFactor(0.4).frame(maxHeight: .infinity)
                    Text(s.of).font(.app(size: 11)).foregroundColor(p.b400).lineLimit(1).minimumScaleFactor(0.8)
                    if s.all > 0 { Track(value: share(s.part, s.all), fill: p.primary, rest: p.b100, height: 6).padding(.top, 3) }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .contentShape(Rectangle())
            }
            .accessibilityLabel("\(s.wird) \(s.big) \(s.of) — سبّح")
        }
    }
}
