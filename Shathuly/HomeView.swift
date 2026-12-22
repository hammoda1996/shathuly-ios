import SwiftUI
import UIKit

/// الرئيسيّةُ أصليّةً — بترتيب الموقع وأندرويد (`HomeScreen.kt`): التحيّة، وأوقاتُ الصلاة بمشهد
/// السماء، والأوراد، ونفحاتُ اليوم، والاستبيانات، والبثُّ والمجالس، والمتابعة، ثمّ القوانين.
struct HomeView: View {
    @EnvironmentObject private var repo: Repo
    @EnvironmentObject private var shell: Shell
    @Environment(\.palette) private var p
    @State private var lesson = ""

    var body: some View {
        ScrollView {
            VStack(spacing: 10) {
                if let s = repo.snap {
                    content(s)
                } else {
                    VStack(spacing: 14) {
                        Image("Logo").resizable().scaledToFit().frame(width: 120, height: 120)
                        Text(repo.lastError.isEmpty ? "جارٍ الجلب…" : "\(repo.lastError) — اسحب الشاشةَ للأسفل لتُعاد المحاولة")
                            .font(.app(size: 13))
                            .foregroundColor(p.b500)
                            .multilineTextAlignment(.center)
                    }
                    .padding(.top, 80)
                    .frame(maxWidth: .infinity)
                }
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 14)
            .frame(maxWidth: 720)
            .frame(maxWidth: .infinity)
        }
        .background(PageBg())
        .refreshable { await repo.refreshAll() }
        .task { await repo.refreshMajalisIfStale() }
        .task(id: repo.home?.liveOn == true) {
            guard repo.home?.liveOn == true, !Demo.on else { return }
            lesson = (try? await Net.get("/api/live/status"))?.str("title") ?? ""
        }
    }

    @ViewBuilder
    private func content(_ s: Snapshot) -> some View {
        let today = Clock.today(s.tz)
        let list = s.awradOn(today)
        let logs = repo.store.logsOn(today)
        let done = list.filter { logs[$0.id]?.done == true }.count
        let h = repo.home
        let manage = s.isAdmin || s.canOrganize || s.canKhalwa || s.canRooms

        Group {
            greeting(s, today: today)
            if let day = s.prayersToday() { PrayersCard(s: s, day: day) }
            AwradToday(s: s, done: done, total: list.count)
            NafahatCard(admin: s.isAdmin)
            if let h { ForEach(h.polls) { PollCard(poll: $0) } }
        }
        Group {
            heading("البثّ والمجالس", Ic.radio).padding(.top, 2)
            HStack(spacing: 8) {
                if let h, h.liveConfigured { liveTile(h) }
                majalisTile
            }
            .fixedSize(horizontal: false, vertical: true)
            .padding(.top, -4)
            if let h, !h.itikafTitle.isEmpty {
                LineCard(title: h.itikafTitle, line: h.itikafLine, color: p.gold600, edge: p.gold500, icon: nil) { shell.go("/itikaf") }
            }
            heading(manage ? "الإدارة والمتابعة" : "المتابعة").padding(.top, 6)
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 150), spacing: 8)], spacing: 8) {
                ForEach(tiles(s)) { StatTile(t: $0) }
            }
            .padding(.top, -4)
        }
        Group {
            if let h, !h.missing.isEmpty { completion(s, h) }
            if let h, !h.googleClient.isEmpty, !h.googleLinked, SignIn.shared.googleReady { GoogleLinkCard() }
            rules
            StatusLine().padding(.top, 4)
        }
    }

    private func heading(_ t: String, _ mark: Mark? = nil) -> some View {
        HStack(spacing: 6) {
            if let mark { Glyph(mark, 16, p.b600) }
            Text(t).font(.app(size: 13, weight: .bold)).foregroundColor(p.b700)
        }
        .padding(.horizontal, 2).lead()
        .accessibilityAddTraits(.isHeader)
    }

    // MARK: - التحيّة

    private func greeting(_ s: Snapshot, today: String) -> some View {
        let hijri = Hijri.text(today, offset: s.hijriOffset)
        return VStack(alignment: .leading, spacing: 2) {
            Text("\u{200F}\(greet())، \(s.firstName)").font(.display(size: 20)).foregroundColor(p.b800)
            (Text(Clock.pretty(today)).foregroundColor(p.b600)
                + Text(hijri.isEmpty ? "" : " · \(hijri)").foregroundColor(p.gold600))
                .font(.app(size: 13))
        }
        .lead()
    }

    private func greet() -> String {
        let hour = Calendar.current.component(.hour, from: Date())
        return hour < 12 ? "صباح الخير" : hour < 18 ? "طاب يومك" : "مساء الخير"
    }

    // MARK: - إكمالُ البيانات

    private func completion(_ s: Snapshot, _ h: HomeData) -> some View {
        Button { shell.go("/profile") } label: {
            VStack(alignment: .leading, spacing: 0) {
                HStack(alignment: .top, spacing: 12) {
                    IconBox(symbol: "person.crop.circle", tint: p.gold600, wash: p.gold500.opacity(0.15))
                    VStack(alignment: .leading, spacing: 2) {
                        Text("أكمل بياناتك يا \(s.firstName)").font(.display(size: 14)).foregroundColor(p.b800)
                        let n = h.missing.count
                        Text("بقيت \(n) \(n == 1 ? "خانة" : "خانات") — بها يعرفك إخوانك").font(.app(size: 12)).foregroundColor(p.b500)
                    }
                    .lead()
                    Text("\(h.completion)%").font(.display(size: 14)).foregroundColor(p.gold600)
                }
                Track(value: Double(h.completion) / 100, fill: p.gold500, rest: p.b50).padding(.top, 12)
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 6) { ForEach(h.missing, id: \.self) { Chip(text: $0) } }
                }
                .padding(.top, 10)
            }
            .padding(20)
            .flat(line: p.gold500)
        }
        .buttonStyle(Pressable())
    }

    // MARK: - البثُّ والمجالس

    private func liveTile(_ h: HomeData) -> some View {
        let on = h.liveOn
        return VStack(alignment: .leading, spacing: 2) {
            HStack(alignment: .top) {
                IconTile(mark: Ic.mic, tint: on ? .white : p.jade, bg: on ? Color(hex: 0xDC2626) : p.surface.opacity(0.8), box: 40)
                Spacer(minLength: 4)
                VStack(alignment: .trailing, spacing: 4) {
                    if on {
                        Text("● على الهواء").font(.app(size: 11, weight: .bold)).foregroundColor(.white).lineLimit(1)
                            .padding(.horizontal, 8).padding(.vertical, 2).background(Capsule().fill(Color(hex: 0xDC2626)))
                    }
                    WaveBars(on: on)
                }
            }
            Spacer(minLength: 6)
            Text("الدرس المباشر").font(.app(size: 14.5, weight: .bold)).foregroundColor(p.b800)
            if on {
                Text(lesson.isEmpty ? "درسٌ قائمٌ الآن" : lesson).font(.app(size: 12.5)).foregroundColor(p.b700).lineLimit(2)
                HStack(spacing: 6) {
                    Glyph(Ic.play, 14, p.onPrimary)
                    Text("استمع الآن" + (h.listeners > 0 ? " · \(arNum(h.listeners))" : "")).font(.app(size: 12.5, weight: .bold)).foregroundColor(p.onPrimary)
                }
                .padding(.horizontal, 10).frame(height: 32)
                .background(RoundedRectangle(cornerRadius: 10).fill(p.primary))
                .padding(.top, 4)
            } else {
                Text("لا بثَّ الآن — يظهر هنا حين يبدأ").font(.app(size: 12.5)).foregroundColor(p.b600).fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(12)
        .frame(maxWidth: .infinity, minHeight: 124, maxHeight: .infinity, alignment: .topLeading)
        .background(LinearGradient(colors: [p.mint, p.surface], startPoint: .top, endPoint: .bottom))
        .clipShape(RoundedRectangle(cornerRadius: 16))
        .overlay(RoundedRectangle(cornerRadius: 16).stroke(on ? Color(hex: p.dark ? 0xEF4444 : 0xFCA5A5, alpha: p.dark ? 0.4 : 0.7) : .clear, lineWidth: 1))
        .contentShape(Rectangle())
        .onTapGesture { shell.go("/live") }
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isButton)
    }

    /// أقربُ مجلسٍ في مدينته: اليومُ ثمّ غداً ثمّ ما بعده.
    private var nearest: (MItem, Int)? {
        guard let data = repo.majalis, let mine = data.cities.first(where: \.mine) else { return nil }
        let c = Calendar.current.dateComponents([.weekday, .hour, .minute], from: Date())
        let dow = (c.weekday ?? 1) - 1, mins = (c.hour ?? 0) * 60 + (c.minute ?? 0)
        var best: (MItem, Int)?
        for m in data.items where m.cityId == mine.id && !m.days.isEmpty {
            guard let off = (0...7).first(where: { m.days.contains((dow + $0) % 7) && !($0 == 0 && m.minutes < mins - 30) }) else { continue }
            if let b = best, off > b.1 || (off == b.1 && m.minutes >= b.0.minutes) { continue }
            best = (m, off)
        }
        return best
    }

    private var majalisTile: some View {
        let near = nearest
        let dow = Calendar.current.component(.weekday, from: Date()) - 1
        let n = repo.majalis?.cities.count ?? 0
        return VStack(alignment: .leading, spacing: 2) {
            IconTile(mark: Ic.mapPin, tint: p.sky, bg: p.surface.opacity(0.8), box: 40)
            Spacer(minLength: 6)
            Text("المجالس").font(.app(size: 14.5, weight: .bold)).foregroundColor(p.b800)
            if let near {
                let day = near.1 == 0 ? "اليوم" : near.1 == 1 ? "غداً" : Clock.arDays[(dow + near.1) % 7]
                Text("\u{200F}\(day) · \(near.0.timeText.isEmpty ? "موعدُه في صفحته" : near.0.timeText)").font(.app(size: 12.5, weight: .bold)).foregroundColor(p.sky800)
                Text(near.0.title).font(.app(size: 12.5)).foregroundColor(p.b700).lineLimit(2)
            } else {
                Text(n > 0 ? "مجالسُ الذكر والعلم في \(arNum(n)) مدن" : "مجالسُ الذكر والعلم ومواعيدُها")
                    .font(.app(size: 12.5)).foregroundColor(p.b600).fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(12)
        .frame(maxWidth: .infinity, minHeight: 124, maxHeight: .infinity, alignment: .topLeading)
        .background(alignment: .topTrailing) { Glyph(Self.mosque, 94, p.sky.opacity(0.25)).offset(x: 4, y: -4) }
        .background(LinearGradient(colors: [p.azure, p.surface], startPoint: .top, endPoint: .bottom))
        .clipShape(RoundedRectangle(cornerRadius: 16))
        .contentShape(Rectangle())
        .onTapGesture { shell.open(Site.tabs[2]) }
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isButton)
    }

    private static let mosque = Mark(
        "M18 100V64h8v36z M16 70h12v3H16z M18 64l4-12 4 12z M34 100V78h70v22z M44 80q0-24 25-30q25 6 25 30z "
            + "M68 50v-6h2v6z M69 37a3.5 3.5 0 1 0 2.6 5.4a2.6 2.6 0 1 1-2.6-5.4z", fill: true, box: 120)

    // MARK: - المتابعة

    private func tiles(_ s: Snapshot) -> [StatTile.Item] {
        var out: [StatTile.Item] = []
        func add(_ mark: Mark, _ label: String, _ n: Int?, _ tone: StatTile.Tone, _ gold: Bool? = nil, _ tap: @escaping () -> Void) {
            out.append(StatTile.Item(id: label, mark: mark, n: n, tone: tone, gold: gold ?? ((n ?? 0) > 0), tap: tap))
        }
        add(Ic.message, "رسائل غير مقروءة", s.unread, .azure, false) { shell.go("/chat") }
        if s.canOrganize { add(Ic.userPlus, "طلبات الانتساب", s.joinsPending, .mint) { shell.go("/admin?tab=joins") } }
        if s.canKhalwa { add(Ic.clipboard, "طلبات الخلوة", s.khalwaPending, .ivory) { shell.go("/admin?tab=khalwa") } }
        if s.canRooms { add(Ic.usersRound, "طلبات الانضمام للغرف", s.roomsPending, .mint) { shell.go("/chat?tab=rooms") } }
        let trend = { shell.go("/commitment") }
        if s.isAdmin && !s.canRooms { add(Ic.trend, "متوسط الالتزام", nil, .mint, false, trend) }
        if !s.isAdmin && !s.canOrganize {
            if s.khalwa { add(Ic.trend, "متوسط الالتزام", nil, .mint, false, trend) }
            else if !s.khalwaOpen { add(Ic.clipboard, "طلبات الخلوة متوقفة الآن", nil, .ivory, false) {} }
            else { add(Ic.clipboard, "طلب الخلوة", nil, .ivory, true) { shell.go("/khalwa") } }
        }
        return out
    }

    private var rules: some View {
        Button { shell.go("/rules") } label: {
            HStack(spacing: 12) {
                IconTile(mark: Ic.scroll, tint: p.gold600, bg: p.gold500.opacity(0.15), box: 40, size: 20)
                VStack(alignment: .leading, spacing: 2) {
                    Text("قوانين الملتقى").font(.app(size: 14, weight: .bold)).foregroundColor(p.b800)
                    Text("آدابه وما ينبغي مراعاته بين الإخوان").font(.app(size: 12.5)).foregroundColor(p.b600)
                }
                .lead()
                Glyph(Ic.chevron, 16, p.b400)
            }
            .padding(.horizontal, 14).padding(.vertical, 10)
            .flat(p.ivory, line: p.gold500.opacity(0.2))
        }
        .buttonStyle(Pressable())
    }
}

/// بطاقةٌ صغيرة: رقمٌ وعنوان، وتذهّب ما ينتظر البتّ.
struct StatTile: View {
    enum Tone { case mint, azure, ivory }
    struct Item: Identifiable {
        let id: String
        let mark: Mark
        let n: Int?
        let tone: Tone
        let gold: Bool
        let tap: () -> Void
    }

    @Environment(\.palette) private var p
    let t: Item

    var body: some View {
        let ink = t.gold ? p.gold600 : t.tone == .mint ? p.jade : t.tone == .azure ? p.sky : p.b700
        Button(action: t.tap) {
            HStack(spacing: 12) {
                IconTile(mark: t.mark, tint: ink, bg: t.gold ? p.gold500.opacity(0.2) : t.tone == .ivory ? p.sand100 : p.surface.opacity(0.9))
                VStack(alignment: .leading, spacing: 0) {
                    if let n = t.n {
                        Text("\(n)").font(.display(size: n == 0 ? 16 : 20)).foregroundColor(t.gold ? p.gold600 : n == 0 ? p.b500 : p.b800)
                    }
                    Text(t.id).font(.app(size: 12.5, weight: t.n == nil ? .bold : .regular)).foregroundColor(t.n == nil ? p.b800 : p.b600)
                        .multilineTextAlignment(.leading).lineLimit(2).minimumScaleFactor(0.85)
                }
                .lead()
            }
            .padding(.horizontal, 12).padding(.vertical, 10)
            .frame(maxWidth: .infinity, minHeight: 72)
            .background(back)
            .clipShape(RoundedRectangle(cornerRadius: 16))
            .overlay(RoundedRectangle(cornerRadius: 16).stroke(t.gold ? p.gold500.opacity(0.35) : t.tone == .ivory ? p.panelLine : .clear, lineWidth: 1))
        }
        .buttonStyle(Pressable())
    }

    private var back: LinearGradient {
        let c: [Color] = t.gold ? [p.gold500.opacity(0.16), p.gold500.opacity(0.05)]
            : t.tone == .mint ? [p.mint.opacity(0.7), p.mint.opacity(0.7)] : t.tone == .azure ? [p.azure, p.azure] : [p.ivory, p.ivory]
        return LinearGradient(colors: c, startPoint: .leading, endPoint: .trailing)
    }
}

/// «أورادك اليوم»: حلقةُ ما أُنجز، والتالي أو ما حان، والمواظبة.
struct AwradToday: View {
    @EnvironmentObject private var shell: Shell
    @Environment(\.palette) private var p
    let s: Snapshot
    let done: Int
    let total: Int
    @State private var shown = 0.0

    var body: some View {
        let all = total > 0 && done >= total
        let gold = Color(hex: 0xC69B50)
        let to = total == 0 ? 0 : Double(done) / Double(total)
        Button { shell.open(Site.tabs[1]) } label: {
            HStack(spacing: 12) {
                ZStack {
                    FillRing(value: shown, on: all ? gold : p.jade, off: all ? p.gold500.opacity(0.25) : p.jade.opacity(0.15))
                    if all { Glyph(Ic.check, 24, gold) } else {
                        (Text(verbatim: "\(done)").foregroundColor(p.b800)
                            + Text(verbatim: "/\(total)").font(.display(size: 12)).foregroundColor(p.b500))
                            .font(.display(size: 14.5)).environment(\.layoutDirection, .leftToRight)
                    }
                }
                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: 6) {
                        Glyph(Ic.bookOpen, 16, p.jade)
                        Text("أورادك اليوم").font(.display(size: 16)).foregroundColor(p.b800)
                    }
                    HStack(alignment: .firstTextBaseline, spacing: 12) {
                        if all { Text("تقبّل الله منك").font(.custom(Mushaf.hafs, fixedSize: 18 * Typeface.scale)).foregroundColor(p.gold600) }
                        else { Text("أنجزتَ \(arNum(done)) من \(arNum(total))").font(.app(size: 13)).foregroundColor(p.b700) }
                        if s.streak > 0 { Text("مواظبة \(days(s.streak))").font(.app(size: 12)).foregroundColor(p.b600).lineLimit(1) }
                    }
                    if !all {
                        if !s.dueWird.isEmpty {
                            Text("حان وقت: \(s.dueWird)").font(.app(size: 12.5, weight: .bold)).foregroundColor(p.gold600).lineLimit(1)
                        } else if !s.nextWird.isEmpty {
                            (Text("التالي: ") + Text(s.nextWird).bold() + Text(s.nextWirdAt.map { " · " + Clock.clock($0, tz: s.tz) } ?? ""))
                                .font(.app(size: 12.5)).foregroundColor(p.b700).lineLimit(1)
                        }
                    }
                }
                .lead()
                Glyph(Ic.chevron, 20, all ? p.gold600 : p.b600)
            }
            .padding(14)
            .background(alignment: .topTrailing) {
                Glyph(Ic.star8, 80, all ? p.gold500.opacity(0.25) : p.jade.opacity(0.15)).offset(x: 24, y: -24)
            }
            .background(alignment: .bottomLeading) {
                Glyph(Ic.star8, 60, all ? p.gold500.opacity(0.2) : p.jade.opacity(0.1)).offset(x: -20, y: 20)
            }
            .background {
                ZStack {
                    p.surface
                    LinearGradient(colors: all ? [p.gold500.opacity(0.14), p.ivory.opacity(0.6), p.surface] : [p.mint, p.surface],
                                   startPoint: .topLeading, endPoint: .bottomTrailing)
                }
            }
            .clipShape(RoundedRectangle(cornerRadius: 24))
            .overlay(RoundedRectangle(cornerRadius: 24).stroke(all ? p.gold500.opacity(0.3) : .clear, lineWidth: 1))
        }
        .buttonStyle(Pressable())
        .accessibilityLabel("أورادك اليوم: " + (all ? "أتممتها" : "\(done) من \(total)") + " — افتح الأوراد")
        .onAppear { shown = to }
        .onChange(of: to) { shown = $0 }
    }

    private func days(_ n: Int) -> String {
        if n == 1 { return "يوم واحد" }
        if n == 2 { return "يومان" }
        let r = n % 100
        return arNum(n) + ((3...10).contains(r) ? " أيام" : r >= 11 ? " يوماً" : " يوم")
    }
}

// MARK: - أوقاتُ الصلاة

struct PrayersCard: View {
    @EnvironmentObject private var shell: Shell
    @Environment(\.palette) private var p
    let s: Snapshot
    let day: PrayerDay
    @State private var ground: CGFloat = 0

    private struct Top: PreferenceKey {
        static var defaultValue: CGFloat = 0
        static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) { value = max(value, nextValue()) }
    }

    var body: some View {
        TimelineView(.periodic(from: .now, by: 1)) { ctx in card(ctx.date.addingTimeInterval(Clock.skew)) }
    }

    private func card(_ now: Date) -> some View {
        let phase = DayPhase.of(day, now)
        let light = phase.light
        let ink = light ? Color.white : Color(hex: 0x10392D)
        let soft = light ? Color.white.opacity(0.9) : Color(hex: 0x21473A)
        let next = s.nextPrayer(now)
        let coming = day.five.firstIndex { ($0.1 ?? .distantPast) > now }
        let tomorrow = next != nil && coming == nil
        let nextIdx = coming ?? (next == nil ? -1 : 0)
        return Button { shell.go("/prayer") } label: {
            VStack(alignment: .leading, spacing: 0) {
                HStack(spacing: 6) {
                    Glyph(Ic.clock, 16, soft)
                    Text("أوقات الصلاة").font(.app(size: 12.5, weight: .bold)).foregroundColor(soft)
                    Spacer(minLength: 2)
                    let wx = s.weather.map { w in " · " + w.text + (w.temp.map { " \($0)°" } ?? "") } ?? ""
                    Text(s.place + wx).font(.app(size: 12.5)).foregroundColor(soft).lineLimit(1)
                    Glyph(Ic.gear, 16, soft)
                }
                if let next {
                    HStack(alignment: .bottom) {
                        VStack(alignment: .leading, spacing: 0) {
                            Text(tomorrow ? "الصلاة القادمة · غداً" : "الصلاة القادمة").font(.app(size: 12.5)).foregroundColor(soft)
                            Text(next.0).font(.display(size: 27)).foregroundColor(ink)
                        }
                        Spacer(minLength: 8)
                        VStack(alignment: .trailing, spacing: 0) {
                            Text("بعد").font(.app(size: 12.5)).foregroundColor(soft)
                            Text(verbatim: Clock.countdown(next.1.timeIntervalSince(now)))
                                .font(.display(size: 27).monospacedDigit()).foregroundColor(Color(hex: light ? 0xF3D79C : 0x805D22))
                                .lineLimit(1).environment(\.layoutDirection, .leftToRight)
                        }
                    }
                    .shadow(color: light ? .black.opacity(0.25) : .clear, radius: 4, y: 1)
                    .padding(.top, 4)
                }
                table(light, ink, soft, nextIdx)
                    .background(GeometryReader { g in Color.clear.preference(key: Top.self, value: g.frame(in: .named("sky")).minY) })
                    .padding(.top, 10)
                if day.estimated {
                    Text("الفجرُ والعشاءُ تقديراً — لطول النهار في بلدك").font(.app(size: 12)).foregroundColor(soft).padding(.top, 6)
                }
            }
            .padding(12)
            .coordinateSpace(name: "sky")
            .background(SkyScene(phase: phase, at: now, weather: s.weather?.kind ?? "clear", ground: ground).equatable())
            .clipShape(RoundedRectangle(cornerRadius: 24))
            .shadow(color: p.shadowTone.opacity(p.dark ? 0 : 0.18), radius: 7, y: 4)
        }
        .buttonStyle(Pressable())
        .accessibilityLabel("أوقات الصلاة وإعداداتها" + (next.map { " — \($0.0) بعد \(Clock.countdown($0.1.timeIntervalSince(now)))" } ?? ""))
        .onPreferenceChange(Top.self) { ground = $0 }
    }

    private func table(_ light: Bool, _ ink: Color, _ soft: Color, _ nextIdx: Int) -> some View {
        HStack(spacing: 4) {
            ForEach(Array(day.shown.enumerated()), id: \.offset) { _, x in
                let on = x.2 >= 0 && x.2 == nextIdx
                let c = x.2 < 0 ? soft : ink
                VStack(spacing: 1) {
                    Text(x.0).font(.app(size: 12, weight: on ? .bold : .regular))
                    Text(x.1.map { Clock.clock($0, tz: s.tz).replacingOccurrences(of: " ص", with: "").replacingOccurrences(of: " م", with: "") } ?? "—")
                        .font(.app(size: 13, weight: .bold))
                }
                .foregroundColor(c).lineLimit(1).minimumScaleFactor(0.7)
                .frame(maxWidth: .infinity).padding(.vertical, 4)
                .background(RoundedRectangle(cornerRadius: 12).fill(!on ? .clear : light ? .white.opacity(0.2) : .white))
                .overlay(RoundedRectangle(cornerRadius: 12).stroke(on ? Color(hex: light ? 0xF3D79C : 0xC69B50, alpha: 0.7) : .clear, lineWidth: 1))
            }
        }
        .padding(4)
        .background(RoundedRectangle(cornerRadius: 16).fill(light ? Color.black.opacity(0.25) : .white.opacity(0.55)))
    }
}

// MARK: - الاستبيان

struct PollCard: View {
    @EnvironmentObject private var repo: Repo
    @Environment(\.palette) private var p
    let poll: Poll
    @State private var failed = false

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(poll.question)
                .font(.app(size: 15, weight: .bold))
                .foregroundColor(p.b800)
            let bits = ["\(poll.answers) إجابة"] + (poll.closesAt.map { ["يُغلق \(Clock.until($0))"] } ?? [])
            Text(bits.joined(separator: " · "))
                .font(.app(size: 11))
                .foregroundColor(p.b400)
                .padding(.top, 4)
            ForEach(Array(poll.options.enumerated()), id: \.offset) { i, opt in
                let chosen = poll.myAnswer == i
                Button {
                    Task { failed = !(await repo.vote(poll, index: i)) }
                } label: {
                    HStack(spacing: 10) {
                        Circle()
                            .strokeBorder(chosen ? .clear : p.b300, lineWidth: 2)
                            .background(Circle().fill(chosen ? p.b600 : .clear))
                            .frame(width: 16, height: 16)
                        Text(opt)
                            .font(.app(size: 13, weight: chosen ? .bold : .regular))
                            .foregroundColor(chosen ? p.b800 : p.b700)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    .padding(.horizontal, 12)
                    .padding(.vertical, 10)
                    .background(RoundedRectangle(cornerRadius: 12).fill(chosen ? p.b50 : .clear))
                    .contentShape(Rectangle())
                }
                .buttonStyle(Pressable())
                .disabled(!repo.voting.isEmpty)
                .padding(.top, 12)
            }
            if failed {
                Text("تعذّر إرسال الإجابة")
                    .font(.app(size: 12))
                    .foregroundColor(p.errFg)
                    .padding(.top, 8)
            }
        }
        .padding(20)
        .flat(line: p.gold500)
    }
}

// MARK: - قطعٌ صغيرة

struct Pill: View {
    let text: String
    let fg: Color
    let bg: Color

    var body: some View {
        Text(text)
            .font(.app(size: 12, weight: .semibold))
            .foregroundColor(fg)
            .lineLimit(1)
            .padding(.horizontal, 10)
            .padding(.vertical, 4)
            .background(Capsule().fill(bg))
    }
}

struct IconBox: View {
    let symbol: String
    let tint: Color
    let wash: Color

    var body: some View {
        Image(systemName: symbol)
            .font(.app(size: 18, weight: .semibold))
            .foregroundColor(tint)
            .frame(width: 40, height: 40)
            .background(RoundedRectangle(cornerRadius: 12).fill(wash))
    }
}

struct LineCard: View {
    @Environment(\.palette) private var p
    let title: String
    let line: String
    let color: Color
    let edge: Color?
    let icon: (String, Color, Color)?
    let tap: () -> Void

    var body: some View {
        Button(action: tap) {
            HStack(spacing: 12) {
                if let icon { IconBox(symbol: icon.0, tint: icon.1, wash: icon.2) }
                VStack(alignment: .leading, spacing: 2) {
                    Text(title).font(.display(size: 15, weight: .bold)).foregroundColor(color)
                    Text(line).font(.app(size: 12)).foregroundColor(p.b500)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                Image(systemName: "chevron.left")
                    .font(.app(size: 13, weight: .semibold))
                    .foregroundColor(p.b300)
            }
            .padding(16)
            .card(edge: edge)
        }
        .buttonStyle(Pressable())
    }
}

struct PulseDot: View {
    let color: Color
    @State private var on = false

    var body: some View {
        Circle()
            .fill(color)
            .frame(width: 8, height: 8)
            .opacity(on ? 0.35 : 1)
            .animation(.easeInOut(duration: 0.9).repeatForever(autoreverses: true), value: on)
            .onAppear { on = true }
    }
}

struct Avatar: View {
    @Environment(\.palette) private var p
    let url: String
    let size: CGFloat

    var body: some View {
        ZStack {
            Circle().fill(p.b100)
            if let u = resolved {
                AsyncImage(url: u) { img in
                    img.resizable().scaledToFill()
                } placeholder: {
                    Color.clear
                }
            } else {
                Image(systemName: "person.fill")
                    .font(.app(size: size * 0.45))
                    .foregroundColor(p.b300)
            }
        }
        .frame(width: size, height: size)
        .clipShape(Circle())
    }

    private var resolved: URL? {
        if url.isEmpty { return nil }
        if url.hasPrefix("http") { return URL(string: url) }
        return URL(string: Site.origin + (url.hasPrefix("/") ? url : "/" + url))
    }
}

// MARK: - «اربط حسابك بجوجل» (2.117)

/// لمن سجّل قبل الدخول بجوجل: يربط حسابَه مرّةً فيدخل به بعدُ بلمسة — ولو كان
/// بريدُ جوجل غيرَ بريده في الملتقى. و«لاحقاً» تُخفيها في هذا الجهاز.
struct GoogleLinkCard: View {
    @EnvironmentObject private var repo: Repo
    @Environment(\.palette) private var p
    @AppStorage("google.link.later") private var later = false
    @State private var busy = false
    @State private var error = ""
    @State private var done = false

    var body: some View {
        if later && !done {
            EmptyView()
        } else {
            VStack(alignment: .leading, spacing: 0) {
                if done {
                    Text("✓ رُبط حسابك بجوجل — تدخل به بعد اليوم بزرّ «المتابعة باستخدام Google».")
                        .font(.app(size: 14, weight: .semibold))
                        .foregroundColor(p.b700)
                } else {
                    HStack(alignment: .top, spacing: 12) {
                        Text("G")
                            .font(.app(size: 20, weight: .bold))
                            .foregroundColor(Color(hex: 0x4285F4))
                            .frame(width: 40, height: 40)
                            .background(RoundedRectangle(cornerRadius: 12).fill(p.b50))
                        VStack(alignment: .leading, spacing: 4) {
                            Text("جديد: الدخول بحساب جوجل")
                                .font(.app(size: 15, weight: .bold))
                                .foregroundColor(p.b800)
                            Text("اربط حسابك بجوجل مرّةً واحدة، ثمّ تدخل به بلمسةٍ دون كلمة مرور — ولو كان بريدُ جوجل غيرَ بريدك هنا.")
                                .font(.app(size: 12))
                                .foregroundColor(p.b500)
                        }
                    }
                    Button(action: link) {
                        Text(busy ? "ننتظر جوجل…" : "اربط حسابي بجوجل")
                            .font(.app(size: 14, weight: .semibold))
                            .foregroundColor(Color(hex: 0x1F1F1F))
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 11)
                            .background(Capsule().fill(Color.white))
                            .overlay(Capsule().stroke(Color(hex: 0xDADCE0), lineWidth: 1))
                    }
                    .buttonStyle(Pressable())
                    .disabled(busy)
                    .padding(.top, 14)
                    if !error.isEmpty {
                        Notice(text: error, bg: p.errBg, fg: p.errFg).padding(.top, 8)
                    }
                    Button("لاحقاً") { later = true }
                        .font(.app(size: 12, weight: .semibold))
                        .foregroundColor(p.b400)
                        .frame(maxWidth: .infinity)
                        .padding(.top, 10)
                }
            }
            .padding(20)
            .card(edge: p.b100)
        }
    }

    private func link() {
        busy = true
        error = ""
        SignIn.shared.reply = { result in
            guard (result["ok"] as? Bool) == true, let token = result["credential"] as? String else {
                busy = false
                if (result["error"] as? String) != "cancel" { error = "لم يكتمل الربط بحساب جوجل — أعد المحاولة" }
                return
            }
            Task {
                let err = await repo.linkGoogle(token)
                busy = false
                if let err { error = err } else { done = true }
            }
        }
        SignIn.shared.google()
    }
}
