import SwiftUI
import UIKit

// MARK: - النموذج (`/api/app/v1/majalis`) — كـ`MajalisData` في أندرويد

struct MCity: Identifiable, Hashable {
    let id: String
    let name: String
    let mine: Bool
    let canManage: Bool
    /// صورتُها في بطاقتها (2.120) — أو خالٍ.
    var image: String = ""
}

struct MItem: Identifiable, Hashable {
    let id: String
    let cityId: String
    let title: String
    let days: [Int]
    let daysText: String
    let timeText: String
    let minutes: Int
    let place: String
    let mapUrl: String
    let details: String
    let image: String
    let canManage: Bool

    /// كم يوماً حتّى أقرب يومٍ له — صفرٌ اليوم، وسبعةٌ إن لم تكن له أيّام.
    func until(_ today: Int) -> Int {
        var best = 7
        for d in days where (0...6).contains(d) { best = min(best, (d - today + 7) % 7) }
        return best
    }
}

struct MajalisData {
    let cities: [MCity]
    let items: [MItem]
    let canAdd: Bool

    static func parse(_ o: JSON) -> MajalisData {
        let cities = o.arr("cities").compactMap { c -> MCity? in
            let id = c.str("id")
            if id.isEmpty { return nil }
            return MCity(id: id, name: c.str("name"), mine: c.bool("mine"), canManage: c.bool("can_manage"), image: c.str("image"))
        }
        let items = o.arr("majalis").map { m in
            MItem(
                id: m.str("id"), cityId: m.str("city_id"), title: m.str("title"),
                days: ((m["days"] as? [Any]) ?? []).compactMap { ($0 as? NSNumber)?.intValue },
                daysText: m.str("days_text"), timeText: m.str("time_text"),
                minutes: m.int("minutes", 24 * 60), place: m.str("place"),
                mapUrl: m.str("map_url"), details: m.str("details"),
                image: m.str("image"), canManage: m.bool("can_manage")
            )
        }
        return MajalisData(cities: cities, items: items, canAdd: o.bool("can_add"))
    }
}

// MARK: - الشاشة

/// المجالسُ أصليّةً — كـ`MajalisScreen.kt`: المدنُ بطاقاتٍ، ثمّ مجالسُ المدينة بأيّامها
/// ووقتها ومكانها وصورتها، و«اليوم» و«غداً»؛ والإضافةُ والتعديلُ في صفحة الموقع.
struct MajalisView: View {
    @EnvironmentObject private var repo: Repo
    @EnvironmentObject private var shell: Shell
    @Environment(\.palette) private var p
    @State private var cityId = ""
    @State private var viewing: URL?

    private var today: Int { Calendar(identifier: .gregorian).component(.weekday, from: Date()) - 1 }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 10) {
                if let data = repo.majalis, let city = data.cities.first(where: { $0.id == cityId }) {
                    cityPage(city, data)
                } else {
                    grid(repo.majalis)
                }
                StatusLine().padding(.top, 8)
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 16)
            .frame(maxWidth: 720)
            .frame(maxWidth: .infinity)
        }
        .background(PageBg())
        .refreshable { await repo.refreshMajalis() }
        .task { await repo.refreshMajalisIfStale() }
        .onChange(of: shell.query) { q in
            if let c = q["city"], !c.isEmpty { cityId = c }
        }
        .onAppear {
            if let c = shell.query["city"], !c.isEmpty { cityId = c }
        }
        .sheet(item: Binding(get: { viewing.map(Shown.init) }, set: { viewing = $0?.url })) { s in
            ImageViewer(url: s.url)
        }
    }

    // MARK: المدن

    @ViewBuilder
    private func grid(_ data: MajalisData?) -> some View {
        VStack(alignment: .leading, spacing: 0) {
        HStack {
            VStack(alignment: .leading, spacing: 2) {
                Text("المجالس").font(.display(size: 20, weight: .bold)).foregroundColor(p.b800)
                Text("اختر مدينةً لترى مجالسها: أيّامَها ووقتَها ومكانَها.")
                    .font(.app(size: 12)).foregroundColor(p.b500)
            }
            Spacer()
            if data?.canAdd == true {
                PillButton(label: "+ إضافة مدينة", primary: true) { shell.goWeb("/majalis") }
            }
        }
        MajalisRemind()
        }
        let cities = data?.cities ?? []
        if cities.isEmpty {
            EmptyCard(text: data == nil ? (repo.majalisError.isEmpty ? "جارٍ الجلب…" : "\(repo.majalisError) — اسحب الشاشةَ للأسفل لتُعاد المحاولة") : "لم تُضف مدنٌ بعد.")
        } else {
            let items = data?.items ?? []
            /* المدنُ بطاقاتٌ متتالية بصورها (2.120) — وعمودان في الآيباد */
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 320), spacing: 10)], spacing: 10) {
                ForEach(cities) { c in
                    let inCity = items.filter { $0.cityId == c.id }
                    let todayN = inCity.filter { $0.until(today) == 0 }.count
                    Button { withAnimation(.easeOut(duration: 0.15)) { cityId = c.id } } label: {
                        CityCard(
                            city: c,
                            count: countText(inCity.count),
                            today: todayN > 0 ? "اليوم: " + (todayN == 1 ? "مجلس" : countText(todayN)) : ""
                        )
                    }
                    .buttonStyle(Pressable())
                }
            }
        }
    }

    // MARK: المدينة

    @ViewBuilder
    private func cityPage(_ c: MCity, _ data: MajalisData) -> some View {
        let list = data.items.filter { $0.cityId == c.id }
            .sorted { ($0.until(today), $0.minutes, $0.title) < ($1.until(today), $1.minutes, $1.title) }
        Button { withAnimation(.easeOut(duration: 0.15)) { cityId = "" } } label: {
            HStack(spacing: 6) {
                Image(systemName: "chevron.right").font(.app(size: 11, weight: .semibold))
                Text("كلّ المدن").font(.app(size: 12, weight: .semibold))
            }
            .foregroundColor(p.b600)
        }
        if let u = absURL(c.image) {
            Color.clear
                .frame(height: 160)
                .overlay(AsyncImage(url: u) { img in img.resizable().scaledToFill() } placeholder: { p.b50 })
                .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
        }
        /* كالموقع: أيقونةُ المدينة في صندوقٍ فاتح، والاسمُ وعددُ مجالسها، ومشاركةٌ بأيقونة */
        HStack(spacing: 12) {
            Image(systemName: "building.2")
                .font(.app(size: 18)).foregroundColor(p.b600)
                .frame(width: 44, height: 44)
                .background(RoundedRectangle(cornerRadius: 12).fill(p.b50))
            VStack(alignment: .leading, spacing: 2) {
                Text(c.name).font(.display(size: 20, weight: .bold)).foregroundColor(p.b800).lineLimit(2)
                Text(countText(list.count) + (c.mine ? " · مدينتك" : ""))
                    .font(.app(size: 12)).foregroundColor(p.b500)
            }
            Spacer()
            Button {
                share("مجالس \(c.name) في الملتقى\n\(Site.origin)/majalis?city=\(c.id)")
            } label: {
                Image(systemName: "square.and.arrow.up").font(.app(size: 16)).foregroundColor(p.b500)
                    .frame(width: 36, height: 36)
                    .tapArea(4)
            }
            .buttonStyle(Pressable())
            .accessibilityLabel("مشاركة مجالس \(c.name)")
        }
        .padding(16)
        .card()
        if data.canAdd || c.canManage {
            HStack(spacing: 8) {
                if data.canAdd { PillButton(label: "+ إضافة مجلس", primary: true) { shell.goWeb("/majalis?city=\(c.id)") } }
                if c.canManage { PillButton(label: "تعديل المدينة") { shell.goWeb("/majalis?city=\(c.id)") } }
            }
        }
        if list.isEmpty {
            EmptyCard(text: "لا مجالس في \(c.name) بعد.")
        } else {
            ForEach(list) { m in itemCard(c, m) }
        }
    }

    private func itemCard(_ c: MCity, _ m: MItem) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            if let u = absURL(m.image) {
                Button { viewing = u } label: {
                    AsyncImage(url: u) { img in img.resizable().scaledToFill() } placeholder: { p.b50 }
                        .frame(height: 170)
                        .frame(maxWidth: .infinity)
                        .clipShape(RoundedRectangle(cornerRadius: 12))
                }
                .buttonStyle(.plain)
                .padding(.bottom, 12)
            }
            HStack(alignment: .top) {
                Text(m.title).font(.display(size: 16, weight: .bold)).foregroundColor(p.b800)
                Spacer()
                switch m.until(today) {
                case 0: GoldChip(text: "اليوم")
                case 1: Chip(text: "غداً")
                default: EmptyView()
                }
            }
            if !m.daysText.isEmpty { line("calendar", m.daysText, bold: true).padding(.top, 10) }
            if !m.timeText.isEmpty { line("clock", m.timeText).padding(.top, 6) }
            if !m.place.isEmpty { line("mappin.and.ellipse", m.place).padding(.top, 6) }
            if !m.details.isEmpty {
                Text(m.details).font(.app(size: 13)).foregroundColor(p.b600).lineSpacing(6).padding(.top, 8)
            }
            Rectangle().fill(p.b50).frame(height: 1).padding(.top, 12)
            /* كالموقع: المشاركةُ أيقونةً في البداية، و«تعديل» في الطرف الآخر */
            HStack(spacing: 6) {
                Button {
                    let lines = ["\(m.title) — \(c.name)",
                                 [m.daysText, m.timeText].filter { !$0.isEmpty }.joined(separator: " · "),
                                 m.place,
                                 "\(Site.origin)/majalis?city=\(c.id)#m-\(m.id)"].filter { !$0.isEmpty }
                    share(lines.joined(separator: "\n"))
                } label: {
                    Image(systemName: "square.and.arrow.up").font(.app(size: 15)).foregroundColor(p.b500)
                        .frame(width: 34, height: 34)
                        .tapArea(5)
                }
                .buttonStyle(Pressable())
                .accessibilityLabel("مشاركة \(m.title)")
                if let map = URL(string: m.mapUrl), map.scheme?.hasPrefix("http") == true {
                    PillButton(label: "📍 الخريطة") { UIApplication.shared.open(map) }
                }
                Spacer()
                if m.canManage {
                    Button("تعديل") { shell.goWeb("/majalis?city=\(c.id)#m-\(m.id)") }
                        .font(.app(size: 12, weight: .semibold)).foregroundColor(p.b700)
                }
            }
            .padding(.top, 8)
        }
        .padding(20)
        .card()
    }

    /// سطرٌ بأيقونةٍ كأيقونات الموقع (التقويمُ والساعةُ والمكان).
    private func line(_ symbol: String, _ text: String, bold: Bool = false) -> some View {
        HStack(alignment: .top, spacing: 8) {
            Image(systemName: symbol).font(.app(size: 13)).foregroundColor(p.b500)
                .frame(width: 18)
                .padding(.top, 1)
            Text(text).font(.app(size: 14, weight: bold ? .bold : .regular))
                .foregroundColor(bold ? p.b800 : p.b600)
                .lineSpacing(3)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private func countText(_ n: Int) -> String {
        switch n {
        case 0: return "لا مجالس بعد"
        case 1: return "مجلسٌ واحد"
        case 2: return "مجلسان"
        case 3...10: return "\(n) مجالس"
        default: return "\(n) مجلساً"
        }
    }
}

// MARK: - قطعٌ مشتركة

struct Shown: Identifiable {
    let url: URL
    var id: String { url.absoluteString }
}

func absURL(_ s: String) -> URL? {
    if s.isEmpty { return nil }
    if s.hasPrefix("http") { return URL(string: s) }
    return URL(string: Site.origin + (s.hasPrefix("/") ? s : "/" + s))
}

/// نافذةُ المشاركة في النظام.
@MainActor
func share(_ text: String) { shareItems([text]) }

func shareItems(_ items: [Any]) {
    guard let top = Shell.topController() else { return }
    let vc = UIActivityViewController(activityItems: items, applicationActivities: nil)
    vc.popoverPresentationController?.sourceView = top.view
    vc.popoverPresentationController?.sourceRect = CGRect(x: top.view.bounds.midX, y: top.view.bounds.midY, width: 0, height: 0)
    top.present(vc, animated: true)
}

struct Letter: View {
    @Environment(\.palette) private var p
    let name: String
    let size: CGFloat

    var body: some View {
        let n = name.trimmingCharacters(in: .whitespaces)
        let base = n.hasPrefix("ال") && n.count > 3 ? String(n.dropFirst(2)) : n
        Text(String(base.prefix(1)).isEmpty ? "م" : String(base.prefix(1)))
            .font(.app(size: size * 0.45, weight: .bold))
            .foregroundColor(p.b600)
            .frame(width: size, height: size)
            .background(RoundedRectangle(cornerRadius: 14).fill(p.b50))
    }
}

struct GoldChip: View {
    @Environment(\.palette) private var p
    let text: String

    var body: some View {
        Text(text)
            .font(.app(size: 11, weight: .semibold))
            .foregroundColor(p.gold600)
            .padding(.horizontal, 9).padding(.vertical, 3)
            .background(Capsule().fill(p.gold500.opacity(0.15)))
    }
}

struct PillButton: View {
    @Environment(\.palette) private var p
    let label: String
    var primary = false
    let tap: () -> Void

    var body: some View {
        Button(action: tap) {
            Text(label)
                .font(.app(size: 12, weight: .semibold))
                .foregroundColor(primary ? .white : p.b700)
                .padding(.horizontal, 12).padding(.vertical, 7)
                .background(RoundedRectangle(cornerRadius: 12).fill(primary ? p.primary : p.b50))
                .tapArea(7)
        }
        .buttonStyle(Pressable())
    }
}

struct EmptyCard: View {
    @Environment(\.palette) private var p
    let text: String

    var body: some View {
        Text(text)
            .font(.app(size: 13)).foregroundColor(p.b500)
            .multilineTextAlignment(.center)
            .frame(maxWidth: .infinity)
            .padding(.vertical, 36).padding(.horizontal, 20)
            .card()
    }
}

/// صورةٌ بملء الشاشة — تُكبَّر بإصبعين، وتُحفظ أو تُشارك.
struct ImageViewer: View {
    @Environment(\.dismiss) private var dismiss
    let url: URL
    @State private var scale: CGFloat = 1
    @State private var last: CGFloat = 1

    var body: some View {
        ZStack(alignment: .topTrailing) {
            Color.black.ignoresSafeArea()
            AsyncImage(url: url) { img in
                img.resizable().scaledToFit()
                    .scaleEffect(scale)
                    .gesture(MagnificationGesture()
                        .onChanged { scale = max(1, min(5, last * $0)) }
                        .onEnded { _ in last = scale })
                    .onTapGesture(count: 2) {
                        withAnimation { scale = scale > 1 ? 1 : 2.5; last = scale }
                    }
            } placeholder: { ProgressView().tint(.white) }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            HStack(spacing: 8) {
                Button { share(url.absoluteString) } label: {
                    Image(systemName: "square.and.arrow.up").font(.app(size: 17, weight: .semibold))
                        .foregroundColor(.white).frame(width: 44, height: 44)
                }
                Button { dismiss() } label: {
                    Image(systemName: "xmark").font(.app(size: 17, weight: .semibold))
                        .foregroundColor(.white).frame(width: 44, height: 44)
                }
            }
            .padding(8)
        }
        .environment(\.layoutDirection, .leftToRight)
    }
}

/// بطاقةُ المدينة (2.120): صورتُها عريضةً وفوقها اسمُها وعددُ مجالسها — ومن بلا صورة فبلون الملتقى.
struct CityCard: View {
    @Environment(\.palette) private var p
    let city: MCity
    let count: String
    let today: String

    var body: some View {
        ZStack(alignment: .bottomLeading) {
            Color.clear
                .overlay {
                    if let u = absURL(city.image) {
                        AsyncImage(url: u) { img in img.resizable().scaledToFill() } placeholder: { p.b200 }
                    } else {
                        LinearGradient(colors: [p.b600, p.b400], startPoint: .leading, endPoint: .trailing)
                            .overlay(
                                Image(systemName: "building.2")
                                    .font(.app(size: 64))
                                    .foregroundColor(.white.opacity(0.18))
                            )
                    }
                }
                .clipped()
            LinearGradient(colors: [.black.opacity(0.75), .black.opacity(0.2), .clear], startPoint: .bottom, endPoint: .top)
            VStack(alignment: .leading, spacing: 3) {
                Text(city.name)
                    .font(.app(size: 21, weight: .bold))
                    .foregroundColor(.white)
                    .lineLimit(1)
                HStack(spacing: 4) {
                    Text(count).foregroundColor(.white.opacity(0.88))
                    if !today.isEmpty {
                        Text("· " + today).fontWeight(.semibold).foregroundColor(Color(hex: 0xFDE68A))
                    }
                }
                .font(.app(size: 12))
            }
            .padding(14)
        }
        .frame(height: 160)
        .frame(maxWidth: .infinity)
        .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
        .overlay(alignment: .topLeading) {
            if city.mine {
                Text("مدينتك")
                    .font(.app(size: 11, weight: .bold))
                    .foregroundColor(.white)
                    .padding(.horizontal, 10).padding(.vertical, 4)
                    .background(Capsule().fill(p.gold500))
                    .padding(10)
            }
        }
        .overlay(
            RoundedRectangle(cornerRadius: 18, style: .continuous)
                .stroke(city.mine ? p.gold500 : .clear, lineWidth: 2)
        )
        .shadow(color: p.shadow, radius: 6, x: 0, y: 2)
    }
}

/// «ذكّرني بمجالس مدينتي» (2.121) — يُحفظ في الخادم (`/api/me/majalis-remind`)، والإشعارُ منه.
struct MajalisRemind: View {
    @Environment(\.palette) private var p
    /// في التنبيهات يظهر ولو لم تكن لمدينته مجالس — فيُقال له ذلك.
    var always = false
    @State private var loaded = false
    @State private var on = false
    @State private var before = 60
    @State private var choices = [30, 60, 120, 180]
    @State private var city = ""
    @State private var cityId = ""
    @State private var busy = false
    @State private var error = ""

    var body: some View {
        /* حاويةٌ تبقى ولو خلت — فـ`Group` الخالي لا يُشغّل `.task` فلا يُجلب شيءٌ أبداً */
        VStack(spacing: 0) {
            if loaded && (always || !cityId.isEmpty) {
                /* سطرٌ واحدٌ صغير (بطلب صاحب الملتقى): مفتاحُه، ووقتُه قائمةٌ منسدلة */
                VStack(alignment: .leading, spacing: 4) {
                    HStack(spacing: 8) {
                        Button { Task { await save(on: !on, before: nil) } } label: {
                            HStack(spacing: 6) {
                                Image(systemName: on ? "checkmark.square.fill" : "square")
                                    .font(.app(size: 17))
                                    .foregroundColor(on ? p.primary : p.b400)
                                Text("🔔 ذكّرني بمجالس مدينتي")
                                    .font(.app(size: 13.5, weight: .semibold))
                                    .foregroundColor(p.b800)
                                    .lineLimit(1)
                            }
                            .tapArea(9)
                        }
                        .accessibilityAddTraits(on ? .isSelected : [])
                        .buttonStyle(.plain)
                        .disabled(busy || city.isEmpty)
                        Spacer(minLength: 4)
                        if on {
                            Menu {
                                ForEach(choices, id: \.self) { m in
                                    Button(label(m)) { Task { await save(on: nil, before: m) } }
                                }
                            } label: {
                                HStack(spacing: 3) {
                                    Text(label(before)).font(.app(size: 12, weight: .semibold))
                                    Image(systemName: "chevron.down").font(.app(size: 9, weight: .bold))
                                }
                                .foregroundColor(p.b700)
                                .padding(.horizontal, 9).padding(.vertical, 5)
                                .background(RoundedRectangle(cornerRadius: 8).fill(p.surface))
                                .overlay(RoundedRectangle(cornerRadius: 8).stroke(p.b100, lineWidth: 1))
                                .tapArea(9)
                            }
                            .accessibilityLabel("وقت التذكير: \(label(before))")
                            .disabled(busy)
                        }
                    }
                    if always && cityId.isEmpty {
                        Text(city.isEmpty ? "حدّد مدينتك في «حسابي» أوّلاً." : "لا مجالسَ مسجّلةٌ لمدينتك بعد.")
                            .font(.app(size: 11)).foregroundColor(p.b500)
                    }
                    if !error.isEmpty {
                        Text(error).font(.app(size: 11)).foregroundColor(p.errFg)
                    }
                }
                .padding(.horizontal, always ? 10 : 12)
                .padding(.vertical, always ? 10 : 9)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(
                    /* في التنبيهات: صندوقٌ فاتحٌ داخل القسم كالموقع؛ وفي المجالس: بطاقةٌ صغيرة */
                    RoundedRectangle(cornerRadius: always ? 12 : 14, style: .continuous)
                        .fill(always ? p.b50 : p.surface)
                        .shadow(color: always ? .clear : p.shadow, radius: 4, x: 0, y: 1)
                )
                /* مسافتُه فوقه منه هو: فإن لم يظهر لم يبقَ مكانَه فراغ */
                .padding(.top, always ? 0 : 12)
            }
        }
        .task { await load() }
    }

    private func label(_ m: Int) -> String {
        switch m {
        case 30: return "قبل نصف ساعة"
        case 60: return "قبل ساعة"
        case 120: return "قبل ساعتين"
        case 180: return "قبل ثلاث ساعات"
        default: return "قبل \(m) دقيقة"
        }
    }

    private func apply(_ o: JSON) {
        on = o.bool("on")
        before = o.int("before", 60)
        let c = ((o["choices"] as? [Any]) ?? []).compactMap { ($0 as? NSNumber)?.intValue }
        if !c.isEmpty { choices = c }
        city = o.str("city")
        cityId = o.str("city_id")
        loaded = true
    }

    private func load() async {
        if Demo.on {
            apply(["on": true, "before": 60, "choices": [30, 60, 120, 180], "city": "إسطنبول", "city_id": "c1"])
            return
        }
        if let o = try? await Net.get("/api/me/majalis-remind") { apply(o) }
    }

    private func save(on newOn: Bool?, before newBefore: Int?) async {
        busy = true
        error = ""
        defer { busy = false }
        var body: JSON = [:]
        if let newOn { body["on"] = newOn }
        if let newBefore { body["before"] = newBefore }
        do {
            apply(try await Net.send("PUT", "/api/me/majalis-remind", body))
        } catch {
            self.error = Net.message(error)
        }
    }
}
