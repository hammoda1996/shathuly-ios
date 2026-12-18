import SwiftUI
import UIKit

/// الأورادُ أصليّةً — على صورة صفحة الأوراد في الموقع وفي تطبيق أندرويد
/// (`AwradScreen.kt`): الرأسُ بأزرار الأيّام، وبطاقةُ النسبة والأعمدة، وأورادُ
/// اليوم، و«أورادي الخاصّة»، وحديثُ الحزب، وسطرُ الحال.
///
/// وتعمل بلا شبكة: تظهر أورادُ اليوم من الجهاز، ويُكتب التعليمُ في الحال،
/// ثمّ يُرسل من نفسه عند أوّل شبكة.
struct AwradView: View {
    @EnvironmentObject private var repo: Repo
    @EnvironmentObject private var shell: Shell
    @EnvironmentObject private var tasbih: Tasbih
    @Environment(\.palette) private var p

    @State private var date = ""
    @State private var range = 14
    /// المواظبةُ كما يحسبها الموقع (`/api/logs`): الحاليّةُ وأطولُها.
    @State private var streakNow = 0
    @State private var streakBest = 0
    @State private var editing: EditTarget?
    @State private var reading: Wird?

    var body: some View {
        ScrollView {
            VStack(spacing: 0) {
                if let s = repo.snap {
                    content(s)
                } else {
                    Text(repo.lastError.isEmpty ? "جارٍ الجلب…" : "\(repo.lastError) — اسحب الشاشةَ للأسفل لتُعاد المحاولة")
                        .font(.app(size: 13))
                        .foregroundColor(p.b500)
                        .multilineTextAlignment(.center)
                        .padding(.top, 60)
                        .frame(maxWidth: .infinity)
                }
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 16)
            .frame(maxWidth: 720)
            .frame(maxWidth: .infinity)
        }
        .background(p.bg.ignoresSafeArea())
        .refreshable { await repo.refreshAll(); await loadStreak() }
        .task { await loadStreak() }
        .overlay(alignment: .bottomTrailing) {
            if repo.snap != nil {
                TasbihButton().padding(16)
            }
        }
        .fullScreenCover(isPresented: $tasbih.open) {
            TasbihScreen()
                .environmentObject(tasbih)
                .environmentObject(repo)
                .environment(\.palette, p)
                .environment(\.layoutDirection, .rightToLeft)
        }
        .onAppear {
            toToday()
            tasbih.refresh()
        }
        .sheet(item: $editing) { target in
            WirdEditor(wird: target.wird)
                .environmentObject(repo)
                .environment(\.palette, p)
                .environment(\.layoutDirection, .rightToLeft)
        }
        .sheet(item: $reading) { w in
            WirdReader(wird: w, date: date, canMark: date <= today)
                .environmentObject(repo)
                .environment(\.palette, p)
                .environment(\.layoutDirection, .rightToLeft)
        }
    }

    private var today: String { Clock.today(repo.snap?.tz ?? "") }

    private func toToday() { date = today }

    @ViewBuilder
    private func content(_ s: Snapshot) -> some View {
        let day = date.isEmpty ? today : date
        let future = day > today
        let list = s.awradOn(day)
        let logs = repo.store.logsOn(day)
        let done = list.filter { logs[$0.id]?.done == true }.count
        let pct = list.isEmpty ? 0 : Int((Double(done) * 100 / Double(list.count)).rounded())

        header(day)
        progressCard(day: day, pct: pct, done: done, total: list.count, s: s)
            .padding(.top, 8)

        if future {
            Notice(text: "لا يمكن تسجيل أوراد ليومٍ لم يأتِ بعد.", bg: p.sand100, fg: p.b700)
                .padding(.top, 12)
        }
        if !repo.lastError.isEmpty {
            Notice(text: repo.lastError, bg: p.errBg, fg: p.errFg)
                .padding(.top, 12)
        }

        if list.isEmpty {
            Text(s.awrad.isEmpty ? "لم تُوضع أورادٌ بعد." : "لم تكن هناك أوراد مقرّرة في هذا اليوم.")
                .font(.app(size: 13))
                .foregroundColor(p.b500)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 32)
                .card()
                .padding(.top, 12)
        } else {
            VStack(spacing: 0) {
                ForEach(Array(list.enumerated()), id: \.element.id) { i, w in
                    if i > 0 { Rectangle().fill(p.b50).frame(height: 1) }
                    WirdRow(wird: w, date: day, done: logs[w.id]?.done == true, future: future)
                }
            }
            .card()
            .padding(.top, 8)
        }

        mine(s, day: day, future: future)
            .padding(.top, 18)

        if !s.hizbHadith.isEmpty {
            VStack(spacing: 8) {
                Text("«\(s.hizbHadith)»")
                    .font(.app(size: 15))
                    .foregroundColor(p.b800)
                    .multilineTextAlignment(.center)
                    .lineSpacing(9)
                if !s.hizbSource.isEmpty {
                    Text(s.hizbSource)
                        .font(.app(size: 11, weight: .semibold))
                        .foregroundColor(p.gold600)
                }
            }
            .frame(maxWidth: .infinity)
            .padding(18)
            .card(edge: p.gold500.opacity(0.3))
            .padding(.top, 12)
        }

        StatusLine()
            .padding(.top, 14)
            .padding(.bottom, 64)
    }

    // MARK: - الرأس

    private func header(_ day: String) -> some View {
        HStack {
            Text("الأوراد اليومية")
                .font(.display(size: 20, weight: .bold))
                .foregroundColor(p.b800)
            Spacer()
            HStack(spacing: 4) {
                /* بنصّ أزرار الموقع نفسِه */
                Ghost(label: "‹ السابق") { move(-1) }
                Ghost(label: "اليوم", enabled: day != today) { date = today }
                Ghost(label: "التالي ›", enabled: day < today) { move(1) }
            }
        }
    }

    /// المواظبةُ من الخادم بحساب الموقع نفسِه — ولا يضرّ إن تعذّرت.
    private func loadStreak() async {
        if Demo.on { streakNow = 12; streakBest = 19; return }
        guard let tz = repo.snap?.tz,
              let o = try? await Net.get("/api/logs?date=\(Clock.today(tz))&days=14"),
              let st = o.obj("streak") else { return }
        streakNow = st.int("current")
        streakBest = st.int("best")
    }

    private func move(_ n: Int) {
        let next = Clock.shift(date.isEmpty ? today : date, n)
        if next > today { return }
        date = next
    }

    // MARK: - بطاقةُ النسبة

    private func progressCard(day: String, pct: Int, done: Int, total: Int, s: Snapshot) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            VStack(alignment: .leading, spacing: 0) {
                Text(Clock.pretty(day))
                    .font(.app(size: 12))
                    .foregroundColor(.white.opacity(0.8))
                HStack(alignment: .bottom) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("\(pct)%")
                            .font(.display(size: 30, weight: .bold))
                            .foregroundColor(.white)
                            .contentTransition(.numericText())
                        Text("أنجزت \(done) من \(total) ورداً")
                            .font(.app(size: 12))
                            .foregroundColor(.white.opacity(0.85))
                    }
                    Spacer()
                    Text(pct == 100 ? "بارك الله فيك، أتممت أورادك" : pct >= 50 ? "أحسنت، أكمل ما بقي" : "بقيت أوراد لم تُنجز بعد")
                        .font(.app(size: 11))
                        .foregroundColor(.white.opacity(0.85))
                }
                .padding(.top, 12)
                Track(value: Double(pct) / 100, fill: .white, rest: .white.opacity(0.25), height: 8)
                    .animation(.easeOut(duration: 0.75), value: pct)
                    .padding(.top, 12)
            }
            .padding(20)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(p.primary)

            HStack(spacing: 4) {
                ForEach([14, 30, 90, 365], id: \.self) { r in
                    let on = range == r
                    Button {
                        range = r
                        Task { await repo.refresh(days: r) }
                    } label: {
                        Text(r == 14 ? "أسبوعان" : r == 30 ? "شهر" : r == 90 ? "ثلاثة أشهر" : "سنة")
                            .font(.app(size: 11, weight: .semibold))
                            .foregroundColor(on ? p.b700 : p.b400)
                            .padding(.horizontal, 10)
                            .padding(.vertical, 5)
                            .background(RoundedRectangle(cornerRadius: 10).fill(on ? p.b100 : .clear))
                    }
                    .buttonStyle(Pressable())
                }
                Spacer()
                Button {
                    shell.go("/commitment")
                } label: {
                    Text("التزامي بالتفصيل ›")
                        .font(.app(size: 11.5, weight: .semibold))
                        .foregroundColor(p.primary)
                }
                .buttonStyle(Pressable())
            }
            .padding(.horizontal, 14)
            .padding(.top, 12)

            /* المواظبة — كالموقع: «مواظبٌ منذ N يوماً · أطول مواظبة: M يوماً» */
            if streakNow > 1 || streakBest > streakNow {
                Text([streakNow > 1 ? "مواظبٌ منذ \(streakNow) يوماً" : "",
                      streakBest > streakNow ? "أطول مواظبة: \(streakBest) يوماً" : ""]
                        .filter { !$0.isEmpty }.joined(separator: " · "))
                    .font(.app(size: 11)).foregroundColor(p.b500)
                    .padding(.horizontal, 14).padding(.top, 6)
            }

            Bars(days: barDays(s), labels: range <= 30)
                .padding(.horizontal, 14)
                .padding(.top, 8)
                .padding(.bottom, 14)
        }
        .card()
    }

    /// ما أُنجز من الجهاز، وما كان مطلوباً من الخادم — والأحدثُ أوّلاً (يميناً).
    private func barDays(_ s: Snapshot) -> [Bars.Day] {
        let active = Set(s.awrad.map(\.id))
        let local = repo.store.doneByDate(active)
        var out: [Bars.Day] = []
        for i in 0..<range {
            let d = Clock.shift(today, -i)
            let need = s.expected[d] ?? 0
            let got = local[d] ?? 0
            let pct = need > 0 ? min(100, Int((Double(got) * 100 / Double(need)).rounded())) : 0
            out.append(Bars.Day(date: d, pct: pct))
        }
        return out
    }

    // MARK: - «أورادي الخاصّة»

    @ViewBuilder
    private func mine(_ s: Snapshot, day: String, future: Bool) -> some View {
        let list = s.mineOn(day)
        let logs = repo.store.logsOn(day)
        let done = list.filter { logs[$0.id]?.done == true }.count
        let others = s.mine.filter { w in !list.contains { $0.id == w.id } }

        VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .bottom) {
                Text("أورادي الخاصّة")
                    .font(.display(size: 17, weight: .bold))
                    .foregroundColor(p.b800)
                Spacer()
                if !list.isEmpty {
                    Text("أنجزتَ \(done) من \(list.count)")
                        .font(.app(size: 11, weight: .semibold))
                        .foregroundColor(p.b500)
                }
            }
            .padding(.horizontal, 4)
            Text("لا يراها غيرك، ولا تدخل في نسبة الالتزام")
                .font(.app(size: 11))
                .foregroundColor(p.b500)
                .padding(.horizontal, 4)
                .padding(.top, 2)

            if !list.isEmpty {
                VStack(spacing: 0) {
                    ForEach(Array(list.enumerated()), id: \.element.id) { i, w in
                        if i > 0 { Rectangle().fill(p.b50).frame(height: 1) }
                        WirdRow(
                            wird: w, date: day, done: logs[w.id]?.done == true, future: future,
                            onEdit: { editing = EditTarget(wird: w) },
                            onRead: w.body.isEmpty ? nil : { reading = w }
                        )
                    }
                }
                .card()
                .padding(.top, 8)
            }

            if !others.isEmpty {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 6) {
                        Text("وفي غير هذا اليوم:")
                            .font(.app(size: 11))
                            .foregroundColor(p.b400)
                        ForEach(others) { w in
                            Button {
                                editing = EditTarget(wird: w)
                            } label: {
                                Text(w.title + ((0...6).contains(w.weekday) ? " · \(Wird.days[w.weekday])" : "") + " ✎")
                                    .font(.app(size: 11, weight: .semibold))
                                    .foregroundColor(p.b600)
                                    .padding(.horizontal, 10)
                                    .padding(.vertical, 6)
                                    .background(RoundedRectangle(cornerRadius: 10).fill(p.b50))
                            }
                            .buttonStyle(Pressable())
                        }
                    }
                }
                .padding(.top, 8)
            }

            if s.mine.count >= 30 {
                Text("بلغتَ ثلاثين ورداً خاصّاً")
                    .font(.app(size: 12))
                    .foregroundColor(p.b500)
                    .frame(maxWidth: .infinity)
                    .padding(.top, 10)
            } else {
                Button {
                    editing = EditTarget(wird: nil)
                } label: {
                    Text("＋ أضف ورداً خاصّاً")
                        .font(.app(size: 14, weight: .bold))
                        .foregroundColor(p.primary)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 14)
                        .background(
                            RoundedRectangle(cornerRadius: 16)
                                .strokeBorder(p.b200, style: StrokeStyle(lineWidth: 2, dash: [6, 4]))
                        )
                        .contentShape(Rectangle())
                }
                .buttonStyle(Pressable())
                .padding(.top, 10)
            }
        }
    }
}

/// ما يُفتح للتعديل: وردٌ قائم، أو لا شيء لوردٍ جديد.
struct EditTarget: Identifiable {
    let wird: Wird?
    var id: String { wird?.id ?? "new" }
}

// MARK: - صفُّ الورد

struct WirdRow: View {
    @EnvironmentObject private var repo: Repo
    @EnvironmentObject private var shell: Shell
    @Environment(\.palette) private var p

    let wird: Wird
    let date: String
    let done: Bool
    let future: Bool
    var onEdit: (() -> Void)? = nil
    var onRead: (() -> Void)? = nil

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .center, spacing: 0) {
                ZStack {
                    if done {
                        RoundedRectangle(cornerRadius: 8).fill(p.primary)
                        Image(systemName: "checkmark")
                            .font(.app(size: 13, weight: .bold))
                            .foregroundColor(.white)
                    } else {
                        RoundedRectangle(cornerRadius: 8).strokeBorder(p.b300, lineWidth: 2)
                    }
                }
                .frame(width: 24, height: 24)
                .animation(.easeOut(duration: 0.15), value: done)

                VStack(alignment: .leading, spacing: 2) {
                    Text(wird.title)
                        .font(.app(size: 15, weight: .bold))
                        .foregroundColor(done ? p.b500 : p.b800)
                        .strikethrough(false)
                    if wird.weekday >= 0 {
                        Text("أسبوعيّ · \(Wird.days[wird.weekday])")
                            .font(.app(size: 10, weight: .semibold))
                            .foregroundColor(p.gold600)
                            .padding(.horizontal, 6)
                            .padding(.vertical, 2)
                            .background(RoundedRectangle(cornerRadius: 6).fill(p.gold500.opacity(0.15)))
                            .padding(.top, 1)
                    }
                    if !wird.prayerAt.isEmpty {
                        Text(wird.prayerAt)
                            .font(.app(size: 12, weight: .semibold))
                            .foregroundColor(p.b600)
                    } else if !wird.prayer.isEmpty {
                        Text("سجّل مدينتك في حسابك ليظهر وقتها")
                            .font(.app(size: 11))
                            .foregroundColor(p.b400)
                    }
                    if !wird.description.isEmpty {
                        Text(wird.description)
                            .font(.app(size: 12))
                            .foregroundColor(p.b500)
                    }
                }
                .padding(.leading, 12)
                .padding(.trailing, 8)
                .frame(maxWidth: .infinity, alignment: .leading)

                VStack(alignment: .trailing, spacing: 4) {
                    if wird.target > 0 {
                        Chip(text: wird.amount)
                            .fixedSize()
                    }
                    if !wird.category.isEmpty {
                        Chip(text: wird.category, color: p.b400, size: 10)
                            .frame(maxWidth: 96, alignment: .trailing)
                    }
                }

                if let onRead {
                    Button(action: onRead) {
                        Text("اقرأ")
                            .font(.app(size: 12, weight: .bold))
                            .foregroundColor(p.primary)
                            .padding(.horizontal, 10)
                            .frame(height: 36)
                            .background(RoundedRectangle(cornerRadius: 10).fill(p.b50))
                    }
                    .buttonStyle(Pressable())
                    .padding(.leading, 6)
                    .accessibilityLabel("اقرأ نصّ «\(wird.title)»")
                }
                if let onEdit {
                    Button(action: onEdit) {
                        Text("✎")
                            .font(.app(size: 17))
                            .foregroundColor(p.b400)
                            .frame(width: 36, height: 36)
                    }
                    .buttonStyle(Pressable())
                    .padding(.leading, 6)
                    .accessibilityLabel("تعديل «\(wird.title)»")
                }
            }
            .padding(16)
            .contentShape(Rectangle())
            .onTapGesture {
                guard !future else { return }
                UIImpactFeedbackGenerator(style: .light).impactOccurred()
                repo.toggle(wird, date: date, done: !done)
            }
            .accessibilityElement(children: .combine)
            .accessibilityAddTraits(done ? [.isButton, .isSelected] : .isButton)

            if !wird.refs.isEmpty {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 6) {
                        Text(wird.refs.count > 1 ? "المراجع" : "المرجع")
                            .font(.app(size: 10, weight: .semibold))
                            .foregroundColor(p.b400)
                        ForEach(wird.refs) { r in
                            Button {
                                if r.inside {
                                    shell.go(r.url)
                                } else if let url = URL(string: r.url) {
                                    UIApplication.shared.open(url)
                                }
                            } label: {
                                Text("\(r.icon)  \(r.title)")
                                    .font(.app(size: 11, weight: .semibold))
                                    .foregroundColor(p.b600)
                                    .lineLimit(1)
                                    .padding(.horizontal, 10)
                                    .padding(.vertical, 6)
                                    .background(RoundedRectangle(cornerRadius: 10).fill(p.b50))
                            }
                            .buttonStyle(Pressable())
                        }
                    }
                    .padding(.horizontal, 16)
                }
                .padding(.bottom, 12)
            }
        }
    }
}

// MARK: - قطعٌ صغيرة

struct Ghost: View {
    @Environment(\.palette) private var p
    let label: String
    var enabled = true
    let tap: () -> Void

    var body: some View {
        Button(action: tap) {
            Text(label)
                .font(.app(size: 12, weight: .semibold))
                .foregroundColor(enabled ? p.b700 : p.b300)
                .lineLimit(1)
                .fixedSize()
                .padding(.horizontal, 12)
                .padding(.vertical, 6)
                .background(RoundedRectangle(cornerRadius: 12).fill(p.b50))
                .tapArea(8)
        }
        .buttonStyle(Pressable())
        .disabled(!enabled)
    }
}

struct Notice: View {
    let text: String
    let bg: Color
    let fg: Color

    var body: some View {
        Text(text)
            .font(.app(size: 12))
            .foregroundColor(fg)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 12)
            .padding(.vertical, 9)
            .background(RoundedRectangle(cornerRadius: 12).fill(bg))
    }
}

/// أعمدةُ المدى — الأحدثُ يميناً، وتُكتب أرقامُ الأيّام في المدى القصير.
struct Bars: View {
    @Environment(\.palette) private var p

    struct Day: Identifiable {
        let date: String
        let pct: Int
        var id: String { date }
    }

    let days: [Day]
    let labels: Bool

    var body: some View {
        HStack(alignment: .bottom, spacing: 1) {
            ForEach(days) { d in
                VStack(spacing: 3) {
                    Spacer(minLength: 0)
                    RoundedRectangle(cornerRadius: 3)
                        .fill(color(d.pct))
                        .frame(height: 64 * CGFloat(max(6, d.pct)) / 100)
                    if labels {
                        Text(String(d.date.suffix(2)).replacingOccurrences(of: "^0", with: "", options: .regularExpression))
                            .font(.app(size: 9))
                            .foregroundColor(p.b400)
                            .lineLimit(1)
                            .minimumScaleFactor(0.6)
                            .frame(height: 11)
                    }
                }
                .frame(maxWidth: .infinity)
            }
        }
        .frame(height: 64 + (labels ? 14 : 0))
    }

    private func color(_ pct: Int) -> Color {
        if pct >= 80 { return p.b500 }
        if pct >= 40 { return p.b300 }
        if pct > 0 { return p.sand300 }
        return p.b50
    }
}

/// «آخر تحديث: قبل دقيقة · بانتظار الإرسال: ٢».
struct StatusLine: View {
    @EnvironmentObject private var repo: Repo
    @Environment(\.palette) private var p

    var body: some View {
        let bits = [
            repo.snap.map { "آخر تحديث: \(Clock.ago($0.fetchedAt))" },
            repo.refreshing ? "جارٍ التحديث…" : nil,
            repo.store.pendingCount > 0 ? "بانتظار الإرسال: \(repo.store.pendingCount)" : nil,
        ].compactMap { $0 }
        Text(bits.joined(separator: " · "))
            .font(.app(size: 11))
            .foregroundColor(p.b400)
            .frame(maxWidth: .infinity)
            .multilineTextAlignment(.center)
    }
}
