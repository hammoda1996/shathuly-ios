import SwiftUI
import WidgetKit

@main
struct ShathulyWidgets: WidgetBundle {
    var body: some Widget {
        AwradWidget()
        PrayerWidget()
        TasbihWidget()
    }
}

/// لحظةٌ تُرسم فيها الأداة، بما كان في الرفّ حينها.
struct Moment: TimelineEntry {
    let date: Date
    let data: WidgetData?
    var armed = false
}

/// متى يُعاد الرسم: عند الصلوات (للمواقيت و«أورادي»)، ومنتصفَ كلّ ليلة، وحين يسقط «تأكيد؟».
struct Provider: TimelineProvider {
    let prayers: Bool
    let tasbih: Bool

    func placeholder(in context: Context) -> Moment { Moment(date: Date(), data: Shelf.data) }

    func getSnapshot(in context: Context, completion: @escaping (Moment) -> Void) {
        completion(Moment(date: Date(), data: Shelf.data))
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<Moment>) -> Void) {
        let now = Date()
        guard let d = Shelf.data else {
            completion(Timeline(entries: moments(now, nil, []), policy: .never))
            return
        }
        var at: Set<Date> = []
        var night = now
        for _ in 0..<7 {
            night = d.midnight(after: night)
            at.insert(night.addingTimeInterval(1))
        }
        if prayers || tasbih {
            for day in d.prayers { for t in day.times { if let t { at.insert(d.device(t).addingTimeInterval(1)) } } }
        }
        let next = at.filter { $0 > now }.sorted().prefix(60)
        completion(Timeline(entries: moments(now, d, Array(next)), policy: .atEnd))
    }

    private func moments(_ now: Date, _ d: WidgetData?, _ next: [Date]) -> [Moment] {
        var out = [Moment(date: now, data: d)]
        if tasbih, let armed = Shelf.armedAt {
            out[0].armed = true
            out.append(Moment(date: armed.addingTimeInterval(Shelf.armFor), data: d))
        }
        return (out + next.map { Moment(date: $0, data: d) }).sorted { $0.date < $1.date }
    }
}

/// إطارٌ واحدٌ للأدوات: الاتّجاه، والوضعُ الذي اختاره في التطبيق أو وضعُ الجهاز، والخلفيّة، وما تفتحه اللمسة.
private struct Frame<Content: View, Back: View>: View {
    @Environment(\.colorScheme) private var scheme
    let path: String
    let content: (Bool) -> Content
    let back: (Bool) -> Back

    private var dark: Bool {
        switch Shelf.defaults.string(forKey: Shelf.themeKey) ?? "" {
        case "dark": return true
        case "light": return false
        default: return scheme == .dark
        }
    }

    var body: some View {
        let inner = content(dark).environment(\.layoutDirection, .rightToLeft).widgetURL(WidgetLinks.url(path))
        if #available(iOS 17.0, *) {
            inner.containerBackground(for: .widget) { back(dark) }
        } else {
            inner.padding(14).frame(maxWidth: .infinity, maxHeight: .infinity).background(back(dark))
        }
    }
}

private struct AwradEntry: View {
    @Environment(\.widgetFamily) private var family
    let m: Moment

    var body: some View {
        Frame(path: "/tasks",
              content: { AwradFace(data: m.data, now: m.date, room: family == .systemLarge ? .large : .medium, dark: $0) },
              back: { Palette(dark: $0).surface })
    }
}

private struct PrayerEntry: View {
    @Environment(\.widgetFamily) private var family
    let m: Moment

    var body: some View {
        Frame(path: "/prayer",
              content: { PrayerFace(data: m.data, now: m.date, room: family == .systemSmall ? .small : .medium, dark: $0) },
              back: { PrayerSky(night: PrayerFace.night(m.data, m.date), dark: $0) })
    }
}

private struct TasbihEntry: View {
    let m: Moment

    var body: some View {
        Frame(path: "/tasbih",
              content: { TasbihFace(data: m.data, now: m.date, armed: m.armed, dark: $0) },
              back: { Palette(dark: $0).surface })
    }
}

struct AwradWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "awrad", provider: Provider(prayers: false, tasbih: false)) { AwradEntry(m: $0) }
            .configurationDisplayName("أوراد اليوم")
            .description("أورادُ يومك، تعلّم ما أتممتَه منها دون فتح التطبيق.")
            .supportedFamilies([.systemMedium, .systemLarge])
    }
}

struct PrayerWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "prayer", provider: Provider(prayers: true, tasbih: false)) { PrayerEntry(m: $0) }
            .configurationDisplayName("أوقات الصلاة")
            .description("مواقيتُ اليوم في مدينتك، وكم بقي إلى الصلاة التالية.")
            .supportedFamilies([.systemSmall, .systemMedium])
    }
}

struct TasbihWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "tasbih", provider: Provider(prayers: false, tasbih: true)) { TasbihEntry(m: $0) }
            .configurationDisplayName("المسبحة")
            .description("سبّح من الشاشة الرئيسيّة، والعددُ هو عددُ المسبحة في التطبيق.")
            .supportedFamilies([.systemSmall, .systemMedium])
    }
}
