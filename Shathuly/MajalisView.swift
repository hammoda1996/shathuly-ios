import SwiftUI
import UIKit

// MARK: - النموذج (`/api/app/v1/majalis`) — كـ`MajalisData` في أندرويد

struct MCity: Identifiable, Hashable {
    let id: String
    let name: String
    let mine: Bool
    let canManage: Bool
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
            return MCity(id: id, name: c.str("name"), mine: c.bool("mine"), canManage: c.bool("can_manage"))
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
        .background(p.bg.ignoresSafeArea())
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
        HStack {
            VStack(alignment: .leading, spacing: 2) {
                Text("المجالس").font(.system(size: 21, weight: .bold)).foregroundColor(p.b800)
                Text("اختر مدينةً لترى مجالسها: أيّامَها ووقتَها ومكانَها.")
                    .font(.system(size: 12)).foregroundColor(p.b500)
            }
            Spacer()
            if data?.canAdd == true {
                PillButton(label: "+ مدينة", primary: true) { shell.goWeb("/majalis") }
            }
        }
        let cities = data?.cities ?? []
        if cities.isEmpty {
            EmptyCard(text: data == nil ? (repo.majalisError.isEmpty ? "جارٍ الجلب…" : "\(repo.majalisError) — اسحب الشاشةَ للأسفل لتُعاد المحاولة") : "لم تُضف مدنٌ بعد.")
        } else {
            let items = data?.items ?? []
            LazyVGrid(columns: [GridItem(.flexible(), spacing: 8), GridItem(.flexible(), spacing: 8)], spacing: 8) {
                ForEach(cities) { c in
                    let inCity = items.filter { $0.cityId == c.id }
                    let todayN = inCity.filter { $0.until(today) == 0 }.count
                    Button { withAnimation(.easeOut(duration: 0.15)) { cityId = c.id } } label: {
                        VStack(alignment: .leading, spacing: 0) {
                            HStack(alignment: .top) {
                                Letter(name: c.name, size: 40)
                                Spacer()
                                if c.mine { GoldChip(text: "مدينتك") }
                            }
                            Text(c.name)
                                .font(.system(size: 16, weight: .bold))
                                .foregroundColor(p.b800)
                                .lineLimit(1)
                                .padding(.top, 12)
                            Text(countText(inCity.count))
                                .font(.system(size: 11)).foregroundColor(p.b500)
                                .padding(.top, 2)
                            Text(todayN > 0 ? "اليوم: " + (todayN == 1 ? "مجلس" : countText(todayN)) : " ")
                                .font(.system(size: 11, weight: .semibold)).foregroundColor(p.gold600)
                                .padding(.top, 4)
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(14)
                        .card(edge: c.mine ? p.gold500 : nil)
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
            Text("→  كلّ المدن").font(.system(size: 12, weight: .semibold)).foregroundColor(p.b600)
        }
        HStack(spacing: 12) {
            Letter(name: c.name, size: 44)
            VStack(alignment: .leading, spacing: 2) {
                Text(c.name).font(.system(size: 20, weight: .bold)).foregroundColor(p.b800).lineLimit(2)
                Text(countText(list.count) + (c.mine ? " · مدينتك" : ""))
                    .font(.system(size: 12)).foregroundColor(p.b500)
            }
            Spacer()
            PillButton(label: "مشاركة") {
                share("مجالس \(c.name) في الملتقى\n\(Site.origin)/majalis?city=\(c.id)")
            }
        }
        .padding(.horizontal, 14).padding(.vertical, 12)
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
                Text(m.title).font(.system(size: 16, weight: .bold)).foregroundColor(p.b800)
                Spacer()
                switch m.until(today) {
                case 0: GoldChip(text: "اليوم")
                case 1: Chip(text: "غداً")
                default: EmptyView()
                }
            }
            if !m.daysText.isEmpty { line("🗓", m.daysText, bold: true).padding(.top, 8) }
            if !m.timeText.isEmpty { line("🕰", m.timeText).padding(.top, 4) }
            if !m.place.isEmpty { line("📍", m.place).padding(.top, 4) }
            if !m.details.isEmpty {
                Text(m.details).font(.system(size: 13)).foregroundColor(p.b600).lineSpacing(6).padding(.top, 8)
            }
            Rectangle().fill(p.b50).frame(height: 1).padding(.top, 12)
            HStack(spacing: 6) {
                if let map = URL(string: m.mapUrl), map.scheme?.hasPrefix("http") == true {
                    PillButton(label: "📍 الخريطة") { UIApplication.shared.open(map) }
                }
                PillButton(label: "مشاركة") {
                    let lines = ["\(m.title) — \(c.name)",
                                 [m.daysText, m.timeText].filter { !$0.isEmpty }.joined(separator: " · "),
                                 m.place,
                                 "\(Site.origin)/majalis?city=\(c.id)#m-\(m.id)"].filter { !$0.isEmpty }
                    share(lines.joined(separator: "\n"))
                }
                Spacer()
                if m.canManage {
                    Button("تعديل") { shell.goWeb("/majalis?city=\(c.id)#m-\(m.id)") }
                        .font(.system(size: 12, weight: .semibold)).foregroundColor(p.b600)
                }
            }
            .padding(.top, 10)
        }
        .padding(14)
        .card()
    }

    private func line(_ mark: String, _ text: String, bold: Bool = false) -> some View {
        HStack(alignment: .top, spacing: 8) {
            Text(mark).font(.system(size: 13))
            Text(text).font(.system(size: 13, weight: bold ? .bold : .regular)).foregroundColor(p.b700).lineSpacing(3)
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
func share(_ text: String) {
    guard let top = Shell.topController() else { return }
    let vc = UIActivityViewController(activityItems: [text], applicationActivities: nil)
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
            .font(.system(size: size * 0.45, weight: .bold))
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
            .font(.system(size: 11, weight: .semibold))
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
                .font(.system(size: 12, weight: .semibold))
                .foregroundColor(primary ? .white : p.b700)
                .padding(.horizontal, 12).padding(.vertical, 7)
                .background(RoundedRectangle(cornerRadius: 12).fill(primary ? p.primary : p.b50))
        }
        .buttonStyle(Pressable())
    }
}

struct EmptyCard: View {
    @Environment(\.palette) private var p
    let text: String

    var body: some View {
        Text(text)
            .font(.system(size: 13)).foregroundColor(p.b500)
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
                    Image(systemName: "square.and.arrow.up").font(.system(size: 17, weight: .semibold))
                        .foregroundColor(.white).frame(width: 44, height: 44)
                }
                Button { dismiss() } label: {
                    Image(systemName: "xmark").font(.system(size: 17, weight: .semibold))
                        .foregroundColor(.white).frame(width: 44, height: 44)
                }
            }
            .padding(8)
        }
        .environment(\.layoutDirection, .leftToRight)
    }
}
