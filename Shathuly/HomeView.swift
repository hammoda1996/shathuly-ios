import SwiftUI
import UIKit

/// الرئيسيّةُ أصليّةً — بترتيب الرئيسيّة في الموقع وفي أندرويد (`HomeScreen.kt`):
/// التحيّة، ثمّ إكمالُ البيانات، ثمّ الأوراد، ثمّ أوقاتُ الصلاة، ثمّ الاستبيانات،
/// ثمّ البطاقاتُ الصغيرة، ثمّ الاعتكاف والدرسُ المباشر والقوانين، ثمّ أحدثُ الأعضاء.
struct HomeView: View {
    @EnvironmentObject private var repo: Repo
    @EnvironmentObject private var shell: Shell
    @Environment(\.palette) private var p

    var body: some View {
        ScrollView {
            VStack(spacing: 12) {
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
            .padding(.horizontal, 14)
            .padding(.vertical, 16)
            .frame(maxWidth: 720)
            .frame(maxWidth: .infinity)
        }
        .background(p.bg.ignoresSafeArea())
        .refreshable { await repo.refreshAll() }
    }

    @ViewBuilder
    private func content(_ s: Snapshot) -> some View {
        let today = Clock.today(s.tz)
        let list = s.awradOn(today)
        let logs = repo.store.logsOn(today)
        let done = list.filter { logs[$0.id]?.done == true }.count
        let pct = list.isEmpty ? 0 : Int((Double(done) * 100 / Double(list.count)).rounded())
        let h = repo.home

        greeting(s, today: today)

        if let h, !h.missing.isEmpty {
            completion(s, h)
        }

        if let h, !h.googleClient.isEmpty, !h.googleLinked, SignIn.shared.googleReady {
            GoogleLinkCard()
        }

        awradCard(s, pct: pct, done: done, total: list.count)

        if let day = s.prayersToday() {
            PrayersCard(s: s, day: day)
        }

        if let h {
            ForEach(h.polls) { poll in PollCard(poll: poll) }
        }

        grid(s)

        if let h, !h.itikafTitle.isEmpty {
            LineCard(title: h.itikafTitle, line: h.itikafLine, color: p.gold600, edge: p.gold500, icon: nil) {
                shell.go("/itikaf")
            }
        }
        if let h, h.liveConfigured {
            LineCard(
                title: h.liveOn ? "الدرس المباشر — على الهواء" : "الدرس المباشر",
                line: h.liveOn
                    ? (h.listeners > 0 ? "اضغط للاستماع — يسمعه \(h.listeners)" : "اضغط للاستماع")
                    : "لا يوجد بثّ الآن — يظهر هنا حين يبدأ",
                color: h.liveOn ? Color(hex: 0xDC2626) : p.b800,
                edge: h.liveOn ? Color(hex: 0xFCA5A5) : nil,
                icon: ("mic", h.liveOn ? Color(hex: 0xDC2626) : p.b600, h.liveOn ? Color(hex: 0xFEE2E2) : p.b50)
            ) { shell.go("/live") }
        }
        LineCard(
            title: "قوانين الملتقى",
            line: "آدابه وما ينبغي مراعاته بين الإخوان",
            color: p.b800, edge: nil,
            icon: ("scroll", p.gold600, p.gold500.opacity(0.15))
        ) { shell.go("/rules") }

        if let h, !h.newest.isEmpty {
            newest(h)
        }

        StatusLine().padding(.top, 4)
    }

    // MARK: - التحيّة

    private func greeting(_ s: Snapshot, today: String) -> some View {
        HStack(alignment: .bottom) {
            VStack(alignment: .leading, spacing: 4) {
                let hijri = Hijri.text(today, offset: s.hijriOffset)
                Text(Clock.pretty(today) + (hijri.isEmpty ? "" : " · \(hijri)"))
                    .font(.app(size: 12))
                    .foregroundColor(p.b500)
                Text("\(greet())، \(s.firstName)")
                    .font(.display(size: 20, weight: .bold))
                    .foregroundColor(p.b800)
            }
            Spacer()
            TimelineView(.periodic(from: .now, by: 15)) { ctx in
                Text(Clock.latinClock(ctx.date.addingTimeInterval(Clock.skew), tz: s.tz))
                    .font(.display(size: 14, weight: .bold))
                    .foregroundColor(p.b600)
                    .environment(\.layoutDirection, .leftToRight)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 4)
                    .background(RoundedRectangle(cornerRadius: 12).fill(p.b50))
            }
        }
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
                        Text("أكمل بياناتك يا \(s.firstName)")
                            .font(.app(size: 15, weight: .bold))
                            .foregroundColor(p.b800)
                        let n = h.missing.count
                        Text("بقيت \(n) \(n == 1 ? "خانة" : "خانات") — بها يعرفك إخوانك")
                            .font(.app(size: 12))
                            .foregroundColor(p.b500)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    Text("\(h.completion)%")
                        .font(.app(size: 15, weight: .bold))
                        .foregroundColor(p.gold600)
                }
                Track(value: Double(h.completion) / 100, fill: p.gold500, rest: p.b50)
                    .padding(.top, 12)
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 6) {
                        ForEach(h.missing, id: \.self) { Chip(text: $0) }
                    }
                }
                .padding(.top, 10)
            }
            .padding(20)
            .card(edge: p.gold500)
        }
        .buttonStyle(Pressable())
    }

    // MARK: - الأوراد

    private func awradCard(_ s: Snapshot, pct: Int, done: Int, total: Int) -> some View {
        Button {
            shell.open(Site.tabs[1])
        } label: {
            HStack(spacing: 20) {
                Ring(pct: pct)
                VStack(alignment: .leading, spacing: 0) {
                    Text("أورادك اليوم")
                        .font(.display(size: 17, weight: .bold))
                        .foregroundColor(p.b800)
                    Text("أنجزت \(done) من \(total)")
                        .font(.app(size: 14))
                        .foregroundColor(p.b500)
                        .padding(.top, 4)
                    Track(value: Double(pct) / 100, fill: p.b600, rest: p.b50)
                        .frame(width: 160)
                        .animation(.easeOut(duration: 0.75), value: pct)
                        .padding(.top, 8)
                    if !s.dueWird.isEmpty {
                        Pill(text: "حان وقت: \(s.dueWird)", fg: p.gold600, bg: p.gold500.opacity(0.1))
                            .padding(.top, 8)
                    } else if !s.nextWird.isEmpty {
                        let at = s.nextWirdAt.map { " · " + Clock.clock($0, tz: s.tz) } ?? ""
                        Pill(text: "الورد التالي: \(s.nextWird)\(at)", fg: p.b600, bg: p.b50)
                            .padding(.top, 8)
                    }
                    if s.streak > 0 {
                        Pill(text: "مواظبة \(s.streak) يوم متتالٍ", fg: p.b600, bg: p.b50)
                            .padding(.top, 8)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .padding(20)
            /* كبطاقة الموقع (`bg-gradient-to-l`): خضرةٌ من اليمين تذوب في البياض نحو اليسار */
            .background(
                LinearGradient(colors: [p.b100.opacity(0.9), p.b50.opacity(0.5), p.surface],
                               startPoint: UnitPoint(x: 1, y: 0.5), endPoint: UnitPoint(x: 0, y: 0.5))
            )
            .card()
        }
        .buttonStyle(Pressable())
    }

    // MARK: - البطاقاتُ الصغيرة

    private struct Stat: Identifiable {
        let id: String
        let big: String
        let small: String
        let color: Color
        let edge: Color?
        var size: CGFloat = 24
        var pulse = false
        let tap: () -> Void
    }

    @ViewBuilder
    private func grid(_ s: Snapshot) -> some View {
        let cards = stats(s)
        VStack(spacing: 12) {
            ForEach(Array(stride(from: 0, to: cards.count, by: 2)), id: \.self) { i in
                HStack(spacing: 12) {
                    statView(cards[i])
                    if i + 1 < cards.count {
                        statView(cards[i + 1])
                    } else {
                        Color.clear.frame(maxWidth: .infinity)
                    }
                }
                .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    private func stats(_ s: Snapshot) -> [Stat] {
        var out: [Stat] = []
        out.append(Stat(id: "unread", big: "\(s.unread)", small: "رسائل غير مقروءة", color: p.b700, edge: nil) {
            shell.go("/chat")
        })
        let officer = !s.isAdmin && s.canOrganize
        let joins = Stat(
            id: "joins", big: "\(s.joinsPending)", small: "طلبات الانتساب",
            color: s.joinsPending > 0 ? p.gold600 : p.b700,
            edge: s.joinsPending > 0 ? p.gold500 : nil,
            pulse: s.joinsPending > 0
        ) { shell.go("/admin?tab=joins") }
        if s.canOrganize && !officer { out.append(joins) }
        if s.canKhalwa {
            out.append(Stat(
                id: "khalwa", big: "\(s.khalwaPending)", small: "طلبات الخلوة",
                color: s.khalwaPending > 0 ? p.gold600 : p.b700,
                edge: s.khalwaPending > 0 ? p.gold500 : nil,
                pulse: s.khalwaPending > 0
            ) { shell.go("/admin?tab=khalwa") })
        }
        if s.canRooms {
            out.append(Stat(
                id: "rooms", big: "\(s.roomsPending)", small: "طلبات الانضمام للغرف",
                color: s.roomsPending > 0 ? p.gold600 : p.b700,
                edge: s.roomsPending > 0 ? p.gold500 : nil,
                pulse: s.roomsPending > 0
            ) { shell.go("/chat?tab=rooms") })
        }
        let commitment = Stat(id: "commitment", big: "\(s.commitment)%", small: "متوسط الالتزام", color: p.b700, edge: nil) {
            shell.go("/commitment")
        }
        if s.isAdmin && !s.canRooms { out.append(commitment) }
        if officer {
            out.append(joins)
        } else if !s.isAdmin {
            if s.khalwa {
                out.append(commitment)
            } else if !s.khalwaOpen {
                out.append(Stat(id: "khalwa-closed", big: "طلبات الخلوة متوقفة الآن", small: "يُفتح البابُ بإذن الله حين يحين موعدها", color: p.b600, edge: nil, size: 14) {})
            } else {
                out.append(Stat(id: "khalwa-ask", big: "طلب الخلوة", small: "التجهيز والأسئلة", color: p.gold600, edge: p.gold500, size: 16) {
                    shell.go("/khalwa")
                })
            }
        }
        return out
    }

    private func statView(_ c: Stat) -> some View {
        Button(action: c.tap) {
            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 6) {
                    Text(c.big)
                        .font(.display(size: c.size, weight: .bold))
                        .foregroundColor(c.color)
                        .lineLimit(2)
                        .minimumScaleFactor(0.7)
                    if c.pulse { PulseDot(color: p.gold500) }
                }
                Text(c.small)
                    .font(.app(size: 12))
                    .foregroundColor(p.b500)
                    .lineLimit(2)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .padding(16)
            /* كبطاقة الموقع: حافّةٌ عريضةٌ في جانبها (ذهبيّةٌ لما ينتظر البتّ)، وتدرّجٌ خفيف */
            .background(
                LinearGradient(
                    colors: c.edge != nil ? [p.gold500.opacity(0.07), p.surface] : [p.surface, p.surface],
                    startPoint: .leading, endPoint: .trailing
                )
            )
            .overlay(alignment: .leading) {
                Rectangle().fill(c.edge ?? p.b200).frame(width: 4)
            }
            .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .stroke(c.edge != nil ? p.gold500.opacity(0.45) : p.b100.opacity(0.7), lineWidth: 1)
            )
            .shadow(color: p.shadow, radius: 6, x: 0, y: 2)
        }
        .buttonStyle(Pressable())
        .frame(maxWidth: .infinity)
    }

    // MARK: - أحدثُ الأعضاء

    private func newest(_ h: HomeData) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Text("أحدث الأعضاء")
                    .font(.display(size: 15, weight: .bold))
                    .foregroundColor(p.b700)
                Spacer()
                Button("عرض الكل") { shell.open(Site.tabs[5]) }
                    .font(.app(size: 12, weight: .semibold))
                    .foregroundColor(p.b500)
            }
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(alignment: .top, spacing: 12) {
                    ForEach(h.newest) { m in
                        Button { shell.go("/members/\(m.id)") } label: {
                            VStack(spacing: 6) {
                                Avatar(url: m.avatar, size: 48)
                                Text(m.firstName)
                                    .font(.app(size: 11))
                                    .foregroundColor(p.b600)
                                    .lineLimit(1)
                            }
                            .frame(width: 64)
                        }
                        .buttonStyle(Pressable())
                    }
                }
            }
        }
        .padding(20)
        .card()
    }
}

// MARK: - أوقاتُ الصلاة

struct PrayersCard: View {
    @EnvironmentObject private var shell: Shell
    @Environment(\.palette) private var p
    let s: Snapshot
    let day: PrayerDay

    var body: some View {
        TimelineView(.periodic(from: .now, by: 1)) { ctx in
            card(now: ctx.date.addingTimeInterval(Clock.skew))
        }
    }

    private func card(now: Date) -> some View {
        let five = day.five
        var current = -1
        for (i, x) in five.enumerated() {
            if let at = x.1, at <= now { current = i }
        }
        let fajr = five[0].1, maghrib = five[3].1
        let night = !((fajr.map { $0 <= now } ?? false) && (maghrib.map { now < $0 } ?? true))
        let strong = night ? Color(hex: 0xF3F8F6) : p.b800
        let mid = night ? Color.white.opacity(0.8) : p.b600
        let dim = night ? Color.white.opacity(0.6) : p.b400
        let faint = night ? Color.white.opacity(0.4) : p.b300
        let next = s.nextPrayer(now)

        return Button { shell.go("/prayer") } label: {
            VStack(alignment: .leading, spacing: 0) {
                HStack(spacing: 4) {
                    Text("أوقات الصلاة")
                        .font(.display(size: 15, weight: .bold))
                        .foregroundColor(strong)
                    Spacer()
                    let wx = s.weather.map { w in [w.text, w.temp.map { "\($0)°" } ?? ""].filter { !$0.isEmpty }.joined(separator: " ") } ?? ""
                    let place = [s.place, wx].filter { !$0.isEmpty }.joined(separator: " · ")
                    if !place.isEmpty {
                        Text(place).font(.app(size: 11)).foregroundColor(dim).lineLimit(1)
                    }
                    Image(systemName: "gearshape")
                        .font(.app(size: 12))
                        .foregroundColor(dim)
                }
                HStack(spacing: 0) {
                    ForEach(Array(day.shown.enumerated()), id: \.offset) { _, item in
                        let label = item.0
                        let at = item.1
                        let idx = item.2
                        let on = idx >= 0 && idx == current
                        let sun = idx < 0
                        VStack(spacing: 2) {
                            Text(label)
                                .font(.app(size: 10.5, weight: on ? .bold : .regular))
                                .foregroundColor(on ? strong : sun ? faint : dim)
                            Text(at.map { Clock.clock($0, tz: s.tz) } ?? "—")
                                .font(.app(size: 11.5, weight: .bold))
                                .foregroundColor(on ? strong : sun ? faint : mid)
                                .lineLimit(1)
                                .minimumScaleFactor(0.7)
                        }
                        .padding(.vertical, 6)
                        .padding(.horizontal, 1)
                        .frame(maxWidth: .infinity)
                        .background(
                            RoundedRectangle(cornerRadius: 12)
                                .fill(on ? (night ? Color.white.opacity(0.15) : p.surface) : .clear)
                        )
                        .overlay(
                            RoundedRectangle(cornerRadius: 12)
                                .stroke(on ? (night ? Color.white.opacity(0.25) : p.gold500.opacity(0.4)) : .clear, lineWidth: 1)
                        )
                    }
                }
                .padding(.top, 12)

                if let next {
                    Rectangle()
                        .fill(night ? Color.white.opacity(0.2) : p.b50)
                        .frame(height: 1)
                        .padding(.top, 12)
                    HStack {
                        Text("\(next.0) بعد")
                            .font(.app(size: 11))
                            .foregroundColor(dim)
                        Spacer()
                        Text(Clock.countdown(next.1.timeIntervalSince(now)))
                            .font(.display(size: 15, weight: .bold).monospacedDigit())
                            .foregroundColor(p.gold600)
                            .environment(\.layoutDirection, .leftToRight)
                    }
                    .padding(.top, 10)
                }
                if day.estimated {
                    Text("الفجرُ والعشاءُ تقديراً — لطول النهار في بلدك")
                        .font(.app(size: 11))
                        .foregroundColor(dim)
                        .padding(.top, 10)
                }
            }
            .padding(16)
            .background(sky(night: night))
            .card()
        }
        .buttonStyle(Pressable())
    }

    private func sky(night: Bool) -> some View {
        LinearGradient(
            /* ألوانُ سماء الموقع (`SkyBack`): ليلٌ أخضرُ داكن، ونهارٌ رمليٌّ يذوب في البياض */
            colors: night
                ? [Color(hex: 0x0E2B26), Color(hex: 0x17453C)]
                : (p.dark ? [Color(hex: 0x1A221E), Color(hex: 0x1F2B25)]
                          : [p.sand100.opacity(0.8), p.sand50.opacity(0.4), p.surface]),
            startPoint: .top, endPoint: .bottom
        )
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
        .card(edge: p.gold500)
    }
}

// MARK: - قطعٌ صغيرة

struct Ring: View {
    @Environment(\.palette) private var p
    let pct: Int

    var body: some View {
        ZStack {
            Circle().stroke(p.b50, lineWidth: 7)
            Circle()
                .trim(from: 0, to: CGFloat(pct) / 100)
                .stroke(p.b600, style: StrokeStyle(lineWidth: 7, lineCap: .round))
                .rotationEffect(.degrees(-90))
                .animation(.easeOut(duration: 0.75), value: pct)
            Text("\(pct)%")
                .font(.display(size: 17, weight: .bold))
                .foregroundColor(p.b700)
        }
        .frame(width: 72, height: 72)
    }
}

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
