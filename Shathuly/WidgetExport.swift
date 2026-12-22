import SwiftUI
import WidgetKit

/// ما بين التطبيق وأدوات الشاشة الرئيسيّة.
@MainActor
enum HomeWidgets {
    /// يُوضع للأدوات ما تعرضه — عند مغادرة التطبيق، فلا يُعاد رسمُها مع كلّ لمسةٍ فيه.
    static func export(_ repo: Repo) {
        guard !Demo.on, let s = repo.snap else { return }
        absorb(repo)
        Shelf.data = build(s, repo)
        Task {
            Vault.put(await Api.cookie())
            WidgetCenter.shared.reloadAllTimelines()
        }
    }

    /// يُؤخذ ما عُلّم في الأداة إلى سجلّ التطبيق.
    static func absorb(_ repo: Repo) {
        let rows = Shelf.marks
        if rows.isEmpty { return }
        repo.absorb(rows)
        Shelf.marks = []
        Shelf.data?.done = done(repo)
    }

    static func wipe() {
        Shelf.wipe()
        UserDefaults.standard.removeObject(forKey: "prayer.doc")
        WidgetCenter.shared.reloadAllTimelines()
    }

    private static func done(_ repo: Repo) -> [String: Set<String>] {
        let today = Clock.today(repo.snap?.tz ?? "")
        var out: [String: Set<String>] = [:]
        for date in [today, Clock.shift(today, 1)] {
            out[date] = Set(repo.store.logsOn(date).values.filter(\.done).map(\.awradId))
        }
        return out
    }

    static func build(_ s: Snapshot, _ repo: Repo) -> WidgetData {
        let today = Clock.today(s.tz)
        let dates = (0..<8).map { Clock.shift(today, $0) }
        /* مواقيتُ الأيّام التالية من صفحة الصلاة — ومواقيتُ الإقلاع مقدَّمة */
        var days: [String: WidgetData.Day] = [:]
        if let raw = UserDefaults.standard.data(forKey: "prayer.doc"),
           let o = (try? JSONSerialization.jsonObject(with: raw)) as? JSON {
            for p in o.arr("days") {
                days[p.str("date")] = .init(date: p.str("date"), times: WidgetData.Day.keys.map { Clock.parse(p.str($0)) }, estimated: p.bool("estimated"))
            }
        }
        for p in s.prayers {
            days[p.date] = .init(date: p.date, times: [p.fajr, p.sunrise, p.dhuhr, p.asr, p.maghrib, p.isha], estimated: p.estimated)
        }
        if s.prayers.isEmpty { days = [:] }
        return WidgetData(
            at: Date(), tz: s.tz, skew: Clock.skew, place: s.place,
            weather: s.weather.map { w in [w.text, w.temp.map { "\($0)°" } ?? ""].filter { !$0.isEmpty }.joined(separator: " ") } ?? "",
            prayers: days.values.filter { $0.date >= today }.sorted { $0.date < $1.date },
            awrad: s.awrad.map { w in
                .init(id: w.id, title: w.title,
                      sub: !w.prayerAt.isEmpty ? w.prayerAt : w.weekday >= 0 ? "أسبوعيّ · \(Clock.arDays[w.weekday])" : "",
                      target: w.target, on: Set(dates.filter { w.activeOn($0) }))
            },
            items: s.tasbih.map { .init(id: $0.id, title: $0.title, target: $0.target, at: $0.at, awradId: $0.awradId) },
            done: done(repo)
        )
    }
}

/// الأدواتُ على شاشةٍ واحدةٍ ببياناتٍ صوريّة — لصور الفحص وحدها (`-demo -screen widgets`).
struct WidgetGallery: View {
    @EnvironmentObject private var repo: Repo
    let dark: Bool

    var body: some View {
        let d = repo.snap.map { HomeWidgets.build($0, repo) }
        let noon = d.flatMap { d in d.prayers.first?.times[3].map { d.device($0).addingTimeInterval(600) } } ?? Date()
        let late = d.flatMap { d in d.prayers.first?.times[5].map { d.device($0).addingTimeInterval(600) } } ?? Date()
        let p = Palette(dark: dark)
        ScrollView {
            VStack(spacing: 14) {
                box(338, 158, p.surface) { AwradFace(data: d, now: noon, room: .medium, dark: dark) }
                box(338, 158, PrayerSky(night: false, dark: dark)) { PrayerFace(data: d, now: noon, room: .medium, dark: dark) }
                HStack(spacing: 14) {
                    box(158, 158, PrayerSky(night: true, dark: dark)) { PrayerFace(data: d, now: late, room: .small, dark: dark) }
                    box(158, 158, p.surface) { TasbihFace(data: d, now: noon, armed: false, dark: dark) }
                }
                box(338, 354, p.surface) { AwradFace(data: d, now: noon, room: .large, dark: dark) }
            }
            .padding(.vertical, 20).frame(maxWidth: .infinity)
        }
        .background(Color(white: dark ? 0.25 : 0.75).ignoresSafeArea())
        .environment(\.layoutDirection, .rightToLeft)
    }

    private func box<B: View, C: View>(_ w: CGFloat, _ h: CGFloat, _ back: B, @ViewBuilder _ c: () -> C) -> some View {
        c().padding(16).frame(width: w, height: h).background(back).clipShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
    }
}
