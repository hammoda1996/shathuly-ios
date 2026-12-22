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
    @State private var renaming: MCity?
    @State private var newName = ""
    @State private var ask: Ask?
    /// المجلسُ الذي فُتح برابطه — يُذهب إليه ويُحاط بالذهبيّ لحظات.
    @State private var focus = ""

    private struct Ask {
        let text: String
        let yes: String
        let run: () -> Void
    }

    private enum Mj {
        static let city = Mark("M4 20V9.5l5-3V20M9 20V4.5l7 3.2V20M16 20v-8.5l4 2V20M2.5 20h19M12 10h1.5M12 13h1.5M12 16h1.5", stroke: 1.7)
        static let cal = Mark("M 6 5 h 12 a 2.5 2.5 0 0 1 2.5 2.5 v 10.5 a 2.5 2.5 0 0 1 -2.5 2.5 h -12 a 2.5 2.5 0 0 1 -2.5 -2.5 v -10.5 a 2.5 2.5 0 0 1 2.5 -2.5 Z M3.5 10h17M8 3v4M16 3v4")
        static let time = Mark("M 3.5 12 a 8.5 8.5 0 1 0 17 0 a 8.5 8.5 0 1 0 -17 0 M12 7.5V12l3 2")
        static let pin = Mark("M12 21s-6.5-5.6-6.5-11a6.5 6.5 0 0 1 13 0c0 5.4-6.5 11-6.5 11Z M 9.6 10 a 2.4 2.4 0 1 0 4.8 0 a 2.4 2.4 0 1 0 -4.8 0")
        static let share = Mark("M 15 5.5 a 2.5 2.5 0 1 0 5 0 a 2.5 2.5 0 1 0 -5 0 M 4 12 a 2.5 2.5 0 1 0 5 0 a 2.5 2.5 0 1 0 -5 0 M 15 18.5 a 2.5 2.5 0 1 0 5 0 a 2.5 2.5 0 1 0 -5 0 M8.8 10.8l6.4-3.6M8.8 13.2l6.4 3.6")
    }

    private var today: Int { Calendar(identifier: .gregorian).component(.weekday, from: Date()) - 1 }

    var body: some View {
        ScrollViewReader { reader in
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    if let data = repo.majalis, let city = data.cities.first(where: { $0.id == cityId }) {
                        cityPage(city, data)
                            .onAppear { reveal(reader) }
                    } else {
                        grid(repo.majalis)
                    }
                    StatusLine().padding(.top, 4)
                }
                .padding(.horizontal, 16)
                .padding(.top, 16).padding(.bottom, 24)
                .frame(maxWidth: 720)
                .frame(maxWidth: .infinity)
                .id("top")
            }
            .onChange(of: cityId) { _ in reader.scrollTo("top", anchor: .top) }
        }
        .background(PageBg())
        .refreshable { await repo.refreshMajalis() }
        .task { await repo.refreshMajalisIfStale() }
        .onChange(of: shell.query) { _ in route() }
        .onAppear { route() }
        .sheet(item: Binding(get: { viewing.map(Shown.init) }, set: { viewing = $0?.url })) { s in
            ImageViewer(url: s.url)
        }
        .alert("اسمُ المدينة", isPresented: Binding(get: { renaming != nil }, set: { if !$0 { renaming = nil } })) {
            TextField("اسمُ المدينة", text: $newName)
            Button("حفظ") {
                let n = newName.trimmingCharacters(in: .whitespaces)
                if let c = renaming, !n.isEmpty, n != c.name { change("PATCH", "cities/\(c.id)", ["name": n], "حُفظ اسمُ المدينة.") }
            }
            Button("إلغاء", role: .cancel) {}
        }
        .confirmationDialog(ask?.text ?? "", isPresented: Binding(get: { ask != nil }, set: { if !$0 { ask = nil } }), titleVisibility: .visible) {
            Button(ask?.yes ?? "", role: .destructive) { ask?.run() }
            Button("إلغاء", role: .cancel) {}
        }
    }

    private func route() {
        if let c = shell.query["city"], !c.isEmpty { cityId = c }
        if let m = shell.query["m"], !m.isEmpty { focus = m }
    }

    private func reveal(_ reader: ScrollViewProxy) {
        guard !focus.isEmpty else { return }
        let id = focus
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.2) { withAnimation { reader.scrollTo(id, anchor: .top) } }
        DispatchQueue.main.asyncAfter(deadline: .now() + 2.7) { if focus == id { focus = "" } }
    }

    private func change(_ method: String, _ path: String, _ body: JSON, _ said: String, then: @escaping () -> Void = {}) {
        Task {
            do {
                _ = try await Net.send(method, "/api/majalis/" + path, body)
                Toast.show(said)
                then()
                await repo.refreshMajalis()
            } catch { Toast.show(Net.message(error)) }
        }
    }

    // MARK: المدن

    @ViewBuilder
    private func grid(_ data: MajalisData?) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                Text("المجالس").font(.display(size: 20)).foregroundColor(p.b800).lead()
                if data?.canAdd == true { pill("+ إضافة مدينة", main: true) { shell.goWeb("/majalis") } }
            }
            Text("اختر مدينةً لترى مجالسها: أيّامَها ووقتَها ومكانَها.")
                .font(.app(size: 12)).foregroundColor(p.b500).padding(.top, 2)
            MajalisRemind()
        }
        let cities = data?.cities ?? []
        if cities.isEmpty {
            BlankCard(text: data == nil ? (repo.majalisError.isEmpty ? "جارٍ الجلب…" : "\(repo.majalisError) — اسحب الشاشةَ للأسفل لتُعاد المحاولة") : "لم تُضف مدنٌ بعد.")
        } else {
            let items = data?.items ?? []
            /* المدنُ بطاقاتٌ متتالية بصورها (2.120) — وعمودان في الآيباد */
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 320), spacing: 12)], spacing: 12) {
                ForEach(cities) { c in
                    let inCity = items.filter { $0.cityId == c.id }
                    let todayN = inCity.filter { $0.until(today) == 0 }.count
                    Button { cityId = c.id } label: {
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

    private func pill(_ label: String, main: Bool = false, _ tap: @escaping () -> Void) -> some View {
        Button(action: tap) {
            Text(label).font(.app(size: 12, weight: .bold)).foregroundColor(main ? p.onPrimary : p.b700).lineLimit(1)
                .padding(.horizontal, 12).frame(height: 34)
                .background(RoundedRectangle(cornerRadius: 12).fill(main ? p.primary : p.b50))
                .tapArea(5)
        }
        .buttonStyle(Pressable())
    }

    private func word(_ label: String, _ color: Color, _ size: CGFloat = 12, _ tap: @escaping () -> Void) -> some View {
        Button(action: tap) {
            Text(label).font(.app(size: size, weight: .bold)).foregroundColor(color).padding(.horizontal, 8).frame(height: 34).tapArea(5)
        }
        .buttonStyle(Pressable())
    }

    // MARK: المدينة

    @ViewBuilder
    private func cityPage(_ c: MCity, _ data: MajalisData) -> some View {
        let list = data.items.filter { $0.cityId == c.id }
            .sorted { ($0.until(today), $0.minutes, $0.title) < ($1.until(today), $1.minutes, $1.title) }
        Button { cityId = "" } label: {
            HStack(spacing: 4) {
                Glyph(Ic.prev, 16, p.b600)
                Text("كلّ المدن").font(.app(size: 12, weight: .bold)).foregroundColor(p.b600)
            }
            .padding(4).tapArea(8)
        }
        .buttonStyle(Pressable())
        if let u = absURL(c.image) {
            Color.clear
                .frame(height: 160)
                .overlay(AsyncImage(url: u) { img in img.resizable().scaledToFill() } placeholder: { p.b50 })
                .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
        }
        /* كالموقع: أيقونةُ المدينة في صندوقٍ فاتح، والاسمُ وعددُ مجالسها، ومشاركةٌ بأيقونة */
        HStack(spacing: 12) {
            IconTile(mark: Mj.city, tint: p.b600, bg: p.b50, size: 20)
            VStack(alignment: .leading, spacing: 0) {
                Text(c.name).font(.display(size: 20)).foregroundColor(p.b800).lineLimit(1)
                Text(countText(list.count) + (c.mine ? " · مدينتك" : "")).font(.app(size: 12)).foregroundColor(p.b500)
            }
            .lead()
            shareButton("مجالس \(c.name)") { share("مجالس \(c.name) في الملتقى\n\(Site.origin)/majalis?city=\(c.id)") }
        }
        .padding(16)
        .flat(line: p.b100.opacity(0.7))
        if data.canAdd || c.canManage { cityTools(c, data, list.count) }
        if list.isEmpty {
            BlankCard(text: "لا مجالس في \(c.name) بعد.")
        } else {
            ForEach(list) { m in itemCard(c, m).id(m.id) }
        }
    }

    private func cityTools(_ c: MCity, _ data: MajalisData, _ n: Int) -> some View {
        Flow(spacing: 8, lineSpacing: 8) {
            if data.canAdd { pill("+ إضافة مجلس", main: true) { shell.goWeb("/majalis?city=\(c.id)") } }
            if c.canManage {
                pill("تعديل اسم المدينة") {
                    newName = c.name
                    renaming = c
                }
                pill(c.image.isEmpty ? "إضافة صورة للمدينة" : "تغيير صورة المدينة") { shell.goWeb("/majalis?city=\(c.id)") }
                if !c.image.isEmpty {
                    word("إزالة الصورة", p.b500) {
                        ask = Ask(text: "إزالةُ صورة \(c.name)؟", yes: "إزالة") { change("PATCH", "cities/\(c.id)", ["image": ""], "أُزيلت الصورة.") }
                    }
                }
                word("حذف المدينة", p.red) {
                    ask = Ask(text: n > 0 ? "حذفُ مدينة «\(c.name)» ومعها \(countText(n)) نهائياً؟" : "حذفُ مدينة «\(c.name)»؟", yes: "حذف") {
                        change("DELETE", "cities/\(c.id)", [:], "حُذفت \(c.name).") { cityId = "" }
                    }
                }
            }
        }
    }

    private func shareButton(_ what: String, _ run: @escaping () -> Void) -> some View {
        Button(action: run) {
            HStack(spacing: 4) {
                Glyph(Mj.share, 16, p.b500)
                Text("مشاركة").font(.app(size: 11, weight: .bold)).foregroundColor(p.b500)
            }
            .padding(.horizontal, 8).frame(height: 32).tapArea(6)
        }
        .buttonStyle(Pressable())
        .accessibilityLabel("مشاركة \(what)")
    }

    private func itemCard(_ c: MCity, _ m: MItem) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            if let u = absURL(m.image) {
                Button { viewing = u } label: {
                    Color.clear.frame(height: 176)
                        .overlay(AsyncImage(url: u) { img in img.resizable().scaledToFill() } placeholder: { p.b50 })
                        .clipped().contentShape(Rectangle())
                }
                .buttonStyle(Pressable())
                .accessibilityLabel("تكبير صورة \(m.title)")
            }
            VStack(alignment: .leading, spacing: 8) {
                HStack(alignment: .top, spacing: 8) {
                    Text(m.title).font(.display(size: 16)).foregroundColor(p.b800).lineSpacing(3).lead()
                    if m.until(today) == 0 { GoldChip(text: "اليوم") }
                    if m.until(today) == 1 {
                        Text("غداً").font(.app(size: 11, weight: .bold)).foregroundColor(p.b700)
                            .padding(.horizontal, 10).padding(.vertical, 2).background(Capsule().fill(p.b50))
                    }
                }
                if !m.daysText.isEmpty { line(Mj.cal, m.daysText, bold: true) }
                if !m.timeText.isEmpty { line(Mj.time, m.timeText) }
                if !m.place.isEmpty { line(Mj.pin, m.place) }
                if !m.details.isEmpty { Text(m.details).font(.app(size: 12)).foregroundColor(p.b600).lineSpacing(8) }
                Hr(color: p.b50)
                HStack(spacing: 4) {
                    if let map = URL(string: m.mapUrl), map.scheme?.hasPrefix("http") == true {
                        Button { UIApplication.shared.open(map) } label: {
                            HStack(spacing: 4) {
                                Glyph(Mj.pin, 14, p.b700)
                                Text("الخريطة").font(.app(size: 11, weight: .bold)).foregroundColor(p.b700)
                            }
                            .padding(.horizontal, 10).frame(height: 28).background(RoundedRectangle(cornerRadius: 8).fill(p.b50)).tapArea(8)
                        }
                        .buttonStyle(Pressable())
                    }
                    shareButton(m.title) {
                        share(["\(m.title) — \(c.name)",
                               [m.daysText, m.timeText].filter { !$0.isEmpty }.joined(separator: " · "),
                               m.place,
                               "\(Site.origin)/majalis?city=\(c.id)#m-\(m.id)"].filter { !$0.isEmpty }.joined(separator: "\n"))
                    }
                    Spacer(minLength: 0)
                    if m.canManage {
                        word("تعديل", p.b600, 11) { shell.goWeb("/majalis?city=\(c.id)#m-\(m.id)") }
                        word("حذف", p.red, 11) {
                            ask = Ask(text: "حذفُ «\(m.title)» نهائياً؟", yes: "حذف") { change("DELETE", m.id, [:], "حُذف المجلس.") }
                        }
                    }
                }
            }
            .padding(16)
        }
        .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
        .flat(line: focus == m.id ? p.gold500 : p.b100.opacity(0.7))
    }

    private func line(_ mark: Mark, _ text: String, bold: Bool = false) -> some View {
        HStack(alignment: .top, spacing: 6) {
            Glyph(mark, 16, p.b700).padding(.top, 2)
            Text(text).font(.app(size: 12, weight: bold ? .bold : .regular)).foregroundColor(p.b700)
                .lineSpacing(4).fixedSize(horizontal: false, vertical: true).lead()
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

@MainActor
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
                        LinearGradient(colors: [Color(hex: p.dark ? 0x1F4437 : 0x184A39), Color(hex: p.dark ? 0x2F6B55 : 0x465A50)],
                                       startPoint: .leading, endPoint: .trailing)
                            .overlay(Glyph(Mark("M4 20V9.5l5-3V20M9 20V4.5l7 3.2V20M16 20v-8.5l4 2V20M2.5 20h19M12 10h1.5M12 13h1.5M12 16h1.5", stroke: 1.7),
                                           44, .white.opacity(0.25)))
                    }
                }
                .clipped()
            LinearGradient(colors: [.black.opacity(0.75), .black.opacity(0.2), .clear], startPoint: .bottom, endPoint: .top)
            VStack(alignment: .leading, spacing: 3) {
                Text(city.name)
                    .font(.display(size: 20))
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
            .padding(16)
        }
        .frame(height: 160)
        .frame(maxWidth: .infinity)
        .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
        .overlay(alignment: .topLeading) {
            if city.mine {
                Text("مدينتك")
                    .font(.app(size: 11, weight: .bold))
                    .foregroundColor(Color(hex: 0x2A1E08))
                    .padding(.horizontal, 10).padding(.vertical, 4)
                    .background(Capsule().fill(p.gold500))
                    .padding(12)
            }
        }
        .overlay(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .stroke(city.mine ? p.gold500.opacity(0.7) : .clear, lineWidth: 2)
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
