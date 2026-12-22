import SwiftUI
import UIKit

/// الأورادُ أصليّةً — كصفحة الموقع و`AwradScreen.kt`: «اليوم» ببطاقة الإنجاز والأسبوع
/// وبطاقاتِ الأوراد و«أورادي الخاصّة»، و«السجلّ»، و«الإحصائيّات».
///
/// وتعمل بلا شبكة: تظهر أورادُ اليوم من الجهاز، ويُكتب التعليمُ في الحال،
/// ثمّ يُرسل من نفسه عند أوّل شبكة.
struct AwradView: View {
    @EnvironmentObject private var repo: Repo
    @EnvironmentObject private var shell: Shell
    @EnvironmentObject private var tasbih: Tasbih
    @Environment(\.palette) private var p

    private enum Tab: Int { case today, history, stats }

    @State private var tab = Tab.today
    @State private var date = ""
    @State private var range = 30
    @State private var onlyLeft = false
    @State private var weekOpen = true
    @State private var flash = ""
    @State private var peek = Set<String>()
    @State private var sorting = false
    /// سجلُّ السنة من الخادم (`/api/logs`): كم أُنجز وكم طُلب، والمواظبة.
    @State private var year: [String: (Int, Int)] = [:]
    @State private var streak: (Int, Int)?
    @State private var editing: EditTarget?
    @State private var reading: Wird?

    var body: some View {
        ScrollViewReader { reader in
            ScrollView {
                VStack(spacing: 0) {
                    if let s = repo.snap {
                        Text("الأوراد اليومية").font(.display(size: 20)).foregroundColor(p.b800).lead()
                        tabs.padding(.top, 8)
                        if !repo.lastError.isEmpty { Notice(text: repo.lastError, bg: p.errBg, fg: p.errFg).padding(.top, 10) }
                        switch tab {
                        case .today: todayPage(s, reader)
                        case .history: history(s)
                        case .stats: stats(s)
                        }
                        StatusLine().padding(.top, 12).padding(.bottom, 64)
                    } else {
                        Text(repo.lastError.isEmpty ? "جارٍ الجلب…" : "\(repo.lastError) — اسحب الشاشةَ للأسفل لتُعاد المحاولة")
                            .font(.app(size: 13)).foregroundColor(p.b500).multilineTextAlignment(.center)
                            .padding(.top, 60).frame(maxWidth: .infinity)
                    }
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 14)
                .frame(maxWidth: 720)
                .frame(maxWidth: .infinity)
                .id("top")
            }
        }
        .background(PageBg())
        .refreshable { await repo.refreshAll(); await loadYear() }
        .task { await loadYear() }
        .overlay(alignment: .bottomTrailing) {
            if repo.snap != nil && tab == .today { TasbihButton().padding(16) }
        }
        .fullScreenCover(isPresented: $tasbih.open) {
            TasbihScreen()
                .environmentObject(tasbih)
                .environmentObject(repo)
                .environment(\.palette, p)
                .environment(\.layoutDirection, .rightToLeft)
        }
        .onAppear {
            date = today
            if Demo.screen == "awrad-history" { tab = .history }
            if Demo.screen == "awrad-stats" { tab = .stats }
            tasbih.refresh()
        }
        .sheet(item: $editing) { target in
            WirdEditor(wird: target.wird)
                .environmentObject(repo)
                .environment(\.palette, p)
                .environment(\.layoutDirection, .rightToLeft)
        }
        .sheet(item: $reading) { w in
            WirdReader(wird: w, date: day, canMark: day <= today)
                .environmentObject(repo)
                .environment(\.palette, p)
                .environment(\.layoutDirection, .rightToLeft)
        }
    }

    private var today: String { Clock.today(repo.snap?.tz ?? "") }
    private var day: String { date.isEmpty ? today : date }

    private var tabs: some View {
        HStack(spacing: 4) {
            tabButton(.today, "اليوم", Ic.bookOpen)
            tabButton(.history, "السجلّ", Ic.calendar)
            tabButton(.stats, "الإحصائيّات", Ic.chart)
        }
        .padding(4)
        .flat(radius: 12)
    }

    private func tabButton(_ t: Tab, _ label: String, _ mark: Mark) -> some View {
        let on = tab == t
        return Button { tab = t } label: {
            HStack(spacing: 6) {
                Glyph(mark, 16, on ? p.onPrimary : p.b700)
                Text(label).font(.app(size: 13.5, weight: .bold)).foregroundColor(on ? p.onPrimary : p.b700).lineLimit(1).minimumScaleFactor(0.8)
            }
            .frame(maxWidth: .infinity, minHeight: 40)
            .background(RoundedRectangle(cornerRadius: 8).fill(on ? p.primary : .clear))
            .contentShape(Rectangle())
        }
        .buttonStyle(Pressable())
        .accessibilityAddTraits(on ? .isSelected : [])
    }

    // MARK: - اليوم

    @ViewBuilder
    private func todayPage(_ s: Snapshot, _ reader: ScrollViewProxy) -> some View {
        let list = s.awradOn(day)
        let logs = repo.store.logsOn(day)
        let done = Set(list.filter { logs[$0.id]?.done == true }.map(\.id))
        let now = Clock.now()
        let isToday = day == today
        let prayers = s.prayers.first { $0.date == today }
        let all = !list.isEmpty && done.count >= list.count
        let next = isToday && !all ? WirdLogic.next(list, done: done, prayers, now) : nil
        let up = next ?? (all ? nil : list.first { !done.contains($0.id) }.map { WirdLogic.Next(wird: $0, due: false, at: nil) })

        AwradProgress(s: s, day: day, isToday: isToday, done: done.count, total: list.count, up: up) {
            guard let id = up?.wird.id else { return }
            onlyLeft = false
            flash = id
            withAnimation { reader.scrollTo(id, anchor: .center) }
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.7) { if flash == id { withAnimation { flash = "" } } }
        }
        .padding(.top, 10)
        week(s).padding(.top, 10)

        if list.isEmpty {
            BlankCard(text: s.awrad.isEmpty ? "لم تُوضع أورادٌ بعد." : "لم تكن هناك أوراد مقرّرة في هذا اليوم.").padding(.top, 10)
        } else {
            filter(list.count, list.count - done.count).padding(.top, 10)
            let groups = WirdLogic.groups(list)
            let nowG = isToday ? WirdLogic.nowGroup(prayers, now) : -1
            let beads = isToday ? Set(tasbih.items.compactMap(\.awradId)) : []
            VStack(spacing: 6) {
                ForEach(list.filter { !(onlyLeft && done.contains($0.id)) }) { w in
                    let st: WirdCard.Status = done.contains(w.id) ? .done : next?.wird.id == w.id ? .current
                        : day < today || (nowG >= 0 && (groups[w.id] ?? 99) < nowG) ? .overdue : .upcoming
                    WirdCard(wird: w, status: st, progress: logs[w.id]?.count ?? 0, quiet: day < today,
                             beads: beads.contains(w.id), open: st != .done || peek.contains(w.id), flash: flash == w.id,
                             mark: { mark(w, st != .done) },
                             toggle: { withAnimation(.easeOut(duration: 0.26)) { if peek.remove(w.id) == nil { peek.insert(w.id) } } },
                             count: { tasbih.launch(w.id) })
                        .id(w.id)
                }
            }
            .padding(.top, 10)
            if onlyLeft && all {
                Text("لم يبقَ شيء — أتممتَ أوراد هذا اليوم.").font(.app(size: 14, weight: .bold)).foregroundColor(p.gold600)
                    .frame(maxWidth: .infinity).padding(20).flat(p.ivory, line: p.gold500.opacity(0.3)).padding(.top, 4)
            }
        }
        mine(s).padding(.top, 14)
        if !s.hizbHadith.isEmpty { hizb(s).padding(.top, 12) }
    }

    private func mark(_ w: Wird, _ done: Bool) {
        guard day <= today else { return }
        UIImpactFeedbackGenerator(style: .light).impactOccurred()
        withAnimation(.easeOut(duration: 0.26)) {
            peek.remove(w.id)
            repo.toggle(w, date: day, done: done)
        }
    }

    private func filter(_ total: Int, _ left: Int) -> some View {
        HStack(spacing: 0) {
            ForEach([false, true], id: \.self) { v in
                let on = onlyLeft == v
                Button { withAnimation(.easeOut(duration: 0.2)) { onlyLeft = v } } label: {
                    Text(v ? "الباقي \(arNum(left))" : "الكلّ \(arNum(total))").font(.app(size: 12.5, weight: .bold))
                        .foregroundColor(on ? p.onPrimary : p.b700).padding(.horizontal, 12).frame(minHeight: 36)
                        .background(RoundedRectangle(cornerRadius: 8).fill(on ? p.primary : .clear)).tapArea(4)
                }
                .buttonStyle(Pressable())
                .accessibilityAddTraits(on ? .isSelected : [])
            }
        }
        .padding(2).flat(radius: 12).lead()
    }

    // MARK: - الأسبوع

    private func pick(_ d: String) {
        if d > today || d == day { return }
        date = d
        peek = []
    }

    private func need(_ s: Snapshot, _ d: String) -> Int { s.expected[d] ?? year[d]?.1 ?? s.awradOn(d).count }

    private func week(_ s: Snapshot) -> some View {
        let last = Clock.shift(day, 3)
        let end = last > today ? today : last
        let got = repo.store.doneByDate(Set(s.awrad.map(\.id)))
        return VStack(spacing: 0) {
            HStack(spacing: 0) {
                GlyphButton(Ic.prev, "اليوم السابق", box: 38) { pick(Clock.shift(day, -1)) }
                Button { withAnimation(.easeOut(duration: 0.2)) { weekOpen.toggle() } } label: {
                    HStack(spacing: 6) {
                        Text(day == today ? "اليوم · \(Clock.pretty(day))" : Clock.pretty(day)).font(.app(size: 13.5, weight: .bold)).foregroundColor(p.b800).lineLimit(1)
                        Glyph(weekOpen ? Ic.up : Ic.down, 16, p.b500)
                    }
                    .frame(maxWidth: .infinity, minHeight: 38).contentShape(Rectangle())
                }
                .buttonStyle(Pressable())
                .accessibilityHint(weekOpen ? "طيّ الأسبوع" : "إظهار الأسبوع")
                GlyphButton(Ic.next, "اليوم التالي", box: 38) { pick(Clock.shift(day, 1)) }
                    .disabled(day >= today).opacity(day >= today ? 0.3 : 1)
            }
            .padding(.horizontal, 6)
            if weekOpen {
                HStack(spacing: 4) {
                    ForEach((0...6).reversed(), id: \.self) { i in
                        let d = Clock.shift(end, -i)
                        weekDay(d, done: got[d] ?? 0, need: need(s, d))
                    }
                }
                .padding(.horizontal, 8)
            }
        }
        .padding(.top, 4).padding(.bottom, weekOpen ? 4 : 2)
        .flat()
    }

    private func weekDay(_ d: String, done: Int, need: Int) -> some View {
        let isT = d == today, v = need > 0 ? Double(done) / Double(need) : 0
        return Button { pick(d) } label: {
            VStack(spacing: 2) {
                Text(isT ? "اليوم" : WirdLogic.short(Clock.weekday(d))).font(.app(size: 11, weight: isT ? .bold : .regular))
                    .foregroundColor(isT ? p.primary : p.b600).lineLimit(1).minimumScaleFactor(0.7)
                ZStack {
                    FillRing(value: v, size: 27, on: v >= 1 ? Color(hex: 0xBF9855) : p.jade, off: p.sand200, radius: 14, width: 4)
                    Text(arNum(Int(d.suffix(2)) ?? 0)).font(.app(size: 11, weight: .bold)).foregroundColor(isT ? p.primary : p.b800)
                }
                .frame(width: 28, height: 28)
            }
            .frame(maxWidth: .infinity).padding(.vertical, 4)
            .background(RoundedRectangle(cornerRadius: 12).fill(d == day ? p.mint : .clear))
            .overlay(RoundedRectangle(cornerRadius: 12).stroke(d == day ? p.primary.opacity(0.4) : .clear, lineWidth: 1))
            .contentShape(Rectangle())
        }
        .buttonStyle(Pressable())
        .accessibilityLabel(Clock.pretty(d) + (need > 0 ? " — \(done) من \(need)" : ""))
    }

    // MARK: - «أورادي الخاصّة»

    private func mine(_ s: Snapshot) -> some View {
        let list = s.mineOn(day)
        let logs = repo.store.logsOn(day)
        let others = s.mine.filter { w in !list.contains { $0.id == w.id } }
        let sort = sorting && s.mine.count > 1
        let shown = sort ? s.mine : list
        return VStack(spacing: 0) {
            HStack(spacing: 6) {
                Text("أورادي الخاصّة").font(.app(size: 13, weight: .bold)).foregroundColor(p.b700)
                WeekChip(text: "لي وحدي")
                Spacer(minLength: 0)
                if !list.isEmpty && !sort {
                    Text("\(arNum(list.filter { logs[$0.id]?.done == true }.count))/\(arNum(list.count))").font(.app(size: 12, weight: .bold)).foregroundColor(p.b600)
                }
                if s.mine.count > 1 {
                    Button { withAnimation { sorting.toggle() } } label: {
                        Text(sort ? "تمّ" : "ترتيب").font(.app(size: 12.5, weight: .bold)).foregroundColor(p.primary)
                            .padding(.horizontal, 8).frame(height: 36).tapArea(4)
                    }
                    .buttonStyle(Pressable())
                }
            }
            .padding(.horizontal, 2).frame(minHeight: 36)
            if !shown.isEmpty {
                VStack(spacing: 0) {
                    ForEach(Array(shown.enumerated()), id: \.element.id) { i, w in
                        if i > 0 { Hr() }
                        if sort { sortRow(s, w, i) } else { mineRow(w, logs[w.id]?.done == true) }
                    }
                }
                .background(alignment: .bottomTrailing) {
                    Glyph(WirdLogic.decor[.personal]!, 96, p.gold600.opacity(0.06)).offset(y: 16)
                }
                .clipShape(RoundedRectangle(cornerRadius: 16))
                .flat(line: p.gold500.opacity(0.25))
                .padding(.top, 6)
            }
            if !others.isEmpty && !sort {
                Flow(spacing: 6, lineSpacing: 6) {
                    Text("وفي غير هذا اليوم:").font(.app(size: 12)).foregroundColor(p.b600).frame(minHeight: 32)
                    ForEach(others) { w in
                        let t = WirdLogic.daysText(WirdLogic.daysOf(w))
                        Button { editing = EditTarget(wird: w) } label: {
                            HStack(spacing: 4) {
                                Text(w.title + (t.isEmpty ? "" : " · \(t)")).font(.app(size: 12, weight: .bold)).lineLimit(1).frame(maxWidth: 230).fixedSize(horizontal: true, vertical: false)
                                Glyph(Ic.pencil, 12, p.b700)
                            }
                            .foregroundColor(p.b700).padding(.horizontal, 8).frame(minHeight: 32)
                            .flat(radius: 8, line: p.sand200).tapArea(6)
                        }
                        .buttonStyle(Pressable())
                        .accessibilityLabel("تعديل «\(w.title)»")
                    }
                }
                .lead().padding(.top, 8)
            }
            if s.mine.count >= 30 {
                Text("بلغتَ ثلاثين ورداً خاصّاً").font(.app(size: 12.5)).foregroundColor(p.b600).padding(.top, 8)
            } else if !sort {
                Button { editing = EditTarget(wird: nil) } label: {
                    HStack(spacing: 8) {
                        Glyph(Ic.plusCircle, 20, p.primary)
                        Text("أضف ورداً خاصّاً").font(.app(size: 14.5, weight: .bold)).foregroundColor(p.primary)
                    }
                    .frame(maxWidth: .infinity, minHeight: 48).flat(line: p.primary.opacity(0.3))
                }
                .buttonStyle(Pressable())
                .padding(.top, 8)
            }
        }
    }

    private func mineRow(_ w: Wird, _ done: Bool) -> some View {
        HStack(spacing: 0) {
            Button { mark(w, !done) } label: {
                HStack(spacing: 12) {
                    WirdTick(done: done, line: p.gold500.opacity(0.6), fill: p.surface, round: true)
                    VStack(alignment: .leading, spacing: 1) {
                        Text(w.title).font(.app(size: 15, weight: .bold)).foregroundColor(done ? p.b500 : p.b800)
                        Flow(spacing: 8, lineSpacing: 2) {
                            if !w.atTime.isEmpty {
                                HStack(spacing: 4) {
                                    SmallMark(mark: Ic.clock, text: WirdLogic.clock12(w.atTime))
                                    if w.remind { Glyph(Ic.bell, 14, p.gold600) }
                                }
                            }
                            if w.target > 0 { SmallMark(mark: Ic.hash, text: "\(arNum(w.target)) \(w.unit)".trimmingCharacters(in: .whitespaces)) }
                            let t = WirdLogic.daysText(WirdLogic.daysOf(w))
                            if !t.isEmpty { WeekChip(text: t) }
                        }
                        if !w.description.isEmpty { Text(w.description).font(.app(size: 12.5)).foregroundColor(p.b600).lineLimit(2) }
                    }
                    .multilineTextAlignment(.leading).lead()
                }
                .padding(.vertical, 8).frame(minHeight: 56).contentShape(Rectangle())
            }
            .buttonStyle(Pressable())
            .accessibilityElement(children: .combine)
            .accessibilityAddTraits(done ? [.isButton, .isSelected] : .isButton)
            if !w.body.isEmpty { GlyphButton(Ic.bookOpen, "اقرأ نصّ «\(w.title)»", box: 42, color: p.b600) { reading = w } }
            GlyphButton(Ic.pencil, "تعديل «\(w.title)»", size: 18, box: 42, color: p.b500) { editing = EditTarget(wird: w) }
        }
        .padding(.leading, 12).padding(.trailing, 6)
    }

    private func sortRow(_ s: Snapshot, _ w: Wird, _ i: Int) -> some View {
        func move(_ j: Int) {
            var ids = s.mine.map(\.id)
            guard ids.indices.contains(j) else { return }
            ids.insert(ids.remove(at: i), at: j)
            Task { if let e = await repo.orderMine(ids) { Toast.show(e) } }
        }
        return HStack(spacing: 0) {
            Text(w.title).font(.app(size: 15, weight: .bold)).foregroundColor(p.b800).lineLimit(1).lead()
            GlyphButton(Ic.arrowUp, "رفع «\(w.title)»", box: 42) { move(i - 1) }.disabled(i == 0).opacity(i == 0 ? 0.25 : 1)
            GlyphButton(Ic.arrowDown, "إنزال «\(w.title)»", box: 42) { move(i + 1) }
                .disabled(i == s.mine.count - 1).opacity(i == s.mine.count - 1 ? 0.25 : 1)
        }
        .padding(.leading, 14).padding(.trailing, 6).frame(minHeight: 52)
    }

    private func hizb(_ s: Snapshot) -> some View {
        VStack(spacing: 8) {
            LinearGradient(colors: [p.gold500.opacity(0), p.gold500.opacity(0.7), p.gold500.opacity(0)], startPoint: .leading, endPoint: .trailing)
                .frame(width: 64, height: 1)
            Text(Mushaf.text("«\(s.hizbHadith)»", size: 18)).foregroundColor(p.b800).multilineTextAlignment(.center).lineSpacing(10)
            if !s.hizbSource.isEmpty { Text(s.hizbSource).font(.app(size: 12.5, weight: .bold)).foregroundColor(p.gold600) }
        }
        .frame(maxWidth: .infinity)
        .padding(20)
        .flat(p.ivory, line: p.gold500.opacity(0.25))
    }

    // MARK: - السجلُّ والإحصائيّات

    /// من الخادم بحساب الموقع نفسِه — ولا يضرّ إن تعذّر.
    private func loadYear() async {
        if Demo.on { streak = (12, 19); return }
        func take(_ o: JSON) {
            var m: [String: (Int, Int)] = [:]
            for h in o.arr("history") { m[h.str("log_date")] = (h.int("done_count"), h.int("expected")) }
            year = m
            streak = o.obj("streak").map { ($0.int("current"), $0.int("best")) }
        }
        if year.isEmpty, let d = repo.store.doc("logs_year"), let o = (try? JSONSerialization.jsonObject(with: d.0)) as? JSON { take(o) }
        guard repo.snap != nil, let o = try? await Net.get("/api/logs?date=\(today)&days=365") else { return }
        if let d = try? JSONSerialization.data(withJSONObject: o) { repo.store.saveDoc("logs_year", d) }
        take(o)
    }

    private struct Day: Identifiable {
        let d: String
        let done: Int
        let need: Int
        var id: String { d }
        var pct: Int { need > 0 ? min(100, Int((Double(done) * 100 / Double(need)).rounded())) : 0 }
    }

    private func days(_ s: Snapshot, _ n: Int) -> [Day] {
        let local = repo.store.doneByDate(Set(s.awrad.map(\.id)))
        return (0..<n).map { i in
            let d = Clock.shift(today, -i)
            let need = s.expected[d] ?? year[d]?.1 ?? (local[d] != nil ? s.awradOn(d).count : 0)
            return Day(d: d, done: max(local[d] ?? 0, i > 2 ? year[d]?.0 ?? 0 : 0), need: need)
        }
    }

    @ViewBuilder
    private func history(_ s: Snapshot) -> some View {
        HStack(spacing: 4) {
            ForEach([14, 30, 90, 365], id: \.self) { n in
                let on = range == n
                Button { range = n } label: {
                    Text(n == 14 ? "أسبوعان" : n == 30 ? "شهر" : n == 90 ? "ثلاثة أشهر" : "سنة").font(.app(size: 12.5, weight: .bold))
                        .foregroundColor(on ? p.b800 : p.b600).padding(.horizontal, 12).frame(minHeight: 36)
                        .background(RoundedRectangle(cornerRadius: 8).fill(on ? p.b100 : .clear)).tapArea(4)
                }
                .buttonStyle(Pressable())
                .accessibilityAddTraits(on ? .isSelected : [])
            }
        }
        .lead().padding(.top, 10)
        let list = days(s, range).filter { $0.need > 0 }
        if list.isEmpty {
            Text("لا سجلَّ بعد في هذه المدّة.").font(.app(size: 14)).foregroundColor(p.b600).padding(.top, 40)
        } else {
            LazyVStack(spacing: 0) {
                ForEach(list) { x in
                    if x.d != list.first?.d { Hr() }
                    Button { date = x.d; tab = .today } label: {
                        HStack(spacing: 8) {
                            Text(x.d == today ? "اليوم" : Clock.pretty(x.d)).font(.app(size: 13.5, weight: .bold)).foregroundColor(p.b800)
                                .lineLimit(1).minimumScaleFactor(0.8).frame(width: 122, alignment: .leading)
                            PctTrack(value: Double(x.pct) / 100, height: 6, fill: x.pct >= 100 ? p.primary : p.fill300, bed: p.b100)
                            Text("\(arNum(x.done))/\(arNum(x.need))").font(.app(size: 12.5, weight: .bold)).foregroundColor(p.b700).frame(width: 46, alignment: .trailing)
                        }
                        .padding(.horizontal, 14).frame(minHeight: 52).contentShape(Rectangle())
                    }
                    .buttonStyle(Pressable())
                }
            }
            .flat()
            .padding(.top, 10)
        }
    }

    @ViewBuilder
    private func stats(_ s: Snapshot) -> some View {
        let all = days(s, 365)
        HStack(spacing: 8) {
            streakBox("المواظبة الحاليّة", streak?.0 ?? s.streak, gold: false)
            streakBox("أطول مواظبة", max(streak?.1 ?? 0, s.streak), gold: true)
        }
        .padding(.top, 10)
        HStack(spacing: 8) {
            rateBox("هذا الأسبوع", all.prefix(7))
            rateBox("هذا الشهر", all.prefix(30))
            rateBox("هذه السنة", all.prefix(365))
        }
        .padding(.top, 12)
        VStack(alignment: .leading, spacing: 8) {
            Text("آخر ثلاثين يوماً").font(.app(size: 13, weight: .bold)).foregroundColor(p.b700)
            HStack(alignment: .bottom, spacing: 3) {
                ForEach(all.prefix(30).reversed()) { x in
                    UnevenTop(radius: 3)
                        .fill(x.pct >= 100 ? p.primary : x.pct >= 50 ? p.fill300 : x.pct > 0 ? p.sand200 : p.sand200.opacity(0.7))
                        .frame(maxWidth: .infinity).frame(height: 96 * CGFloat(max(6, x.pct)) / 100)
                        .accessibilityLabel("\(x.d) — \(x.pct)٪")
                }
            }
            .frame(height: 96, alignment: .bottom)
        }
        .padding(12).flat(line: p.sand200.opacity(0.7)).padding(.top, 12)
        Button { shell.go("/commitment") } label: {
            HStack(spacing: 4) {
                Text("التزامي بالتفصيل").font(.app(size: 14, weight: .bold)).foregroundColor(p.primary)
                Glyph(Ic.next, 16, p.primary)
            }
            .frame(maxWidth: .infinity, minHeight: 48).flat()
        }
        .buttonStyle(Pressable())
        .padding(.top, 12)
    }

    private func streakBox(_ t: String, _ n: Int, gold: Bool) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(t).font(.app(size: 12.5)).foregroundColor(p.b600)
            HStack(alignment: .firstTextBaseline, spacing: 5) {
                Text(arNum(n)).font(.display(size: 24)).foregroundColor(gold ? p.gold600 : p.b800)
                Text("يوماً").font(.app(size: 14, weight: .bold)).foregroundColor(p.b600)
            }
        }
        .lead().padding(12)
        .background(RoundedRectangle(cornerRadius: 16).fill(gold ? p.gold500.opacity(0.06) : .clear))
        .flat(line: gold ? p.gold500.opacity(0.3) : p.sand200.opacity(0.7))
    }

    private func rateBox(_ t: String, _ part: ArraySlice<Day>) -> some View {
        let need = part.reduce(0) { $0 + $1.need }, done = part.reduce(0) { $0 + min($1.done, $1.need) }
        return VStack(spacing: 0) {
            Text("\(arNum(need > 0 ? Int((Double(done) * 100 / Double(need)).rounded()) : 0))٪").font(.display(size: 20)).foregroundColor(p.primary)
            Text(t).font(.app(size: 12)).foregroundColor(p.b600).lineLimit(1).minimumScaleFactor(0.8)
        }
        .frame(maxWidth: .infinity).padding(12).flat(line: p.sand200.opacity(0.7))
    }
}

/// عمودٌ مستديرُ الرأس.
private struct UnevenTop: Shape {
    let radius: CGFloat
    func path(in r: CGRect) -> Path {
        Path(UIBezierPath(roundedRect: r, byRoundingCorners: [.topLeft, .topRight], cornerRadii: CGSize(width: radius, height: radius)).cgPath)
    }
}

/// ما يُفتح للتعديل: وردٌ قائم، أو لا شيء لوردٍ جديد.
struct EditTarget: Identifiable {
    let wird: Wird?
    var id: String { wird?.id ?? "new" }
}

// MARK: - بطاقةُ الإنجاز

struct AwradProgress: View {
    @Environment(\.palette) private var p
    let s: Snapshot
    let day: String
    let isToday: Bool
    let done: Int
    let total: Int
    let up: WirdLogic.Next?
    let go: () -> Void
    @State private var shown = 0.0

    private static let skyline = Mark(
        "M60 70V30h8v40z M56 38h16v3H56z M60 30l4-12 4 12z M332 70V30h8v40z M328 38h16v3h-16z M332 30l4-12 4 12z "
            + "M120 70V52h160v18z M150 54q0-30 50-38q50 8 50 38z M199 16v-8h2v8z M0 66h400v4H0z", fill: true, box: 400)

    var body: some View {
        let all = total > 0 && done >= total
        let to = total == 0 ? 0 : Double(done) / Double(total)
        let gold = Color(hex: 0xE3C27E), sand = Color(hex: 0xD9B26C), dark = Color(hex: 0x103D31), soft = Color.white.opacity(0.9)
        Button(action: go) {
            HStack(spacing: 0) {
                ZStack {
                    FillRing(value: shown, size: 60, on: sand, off: .white.opacity(0.14), width: 3.2)
                    if all { Glyph(Ic.check, 28, gold) }
                    else { Text("\(arNum(Int((to * 100).rounded())))٪").font(.display(size: 16)).foregroundColor(.white) }
                }
                VStack(alignment: .leading, spacing: 2) {
                    Text((isToday ? "أورادك اليوم" : Clock.pretty(day)) + (s.streak > 1 ? " · مواظبٌ \(arNum(s.streak)) يوماً" : ""))
                        .font(.app(size: 12.5)).foregroundColor(soft).lineLimit(1).minimumScaleFactor(0.85)
                    if all {
                        Text("أتممتَ أورادك اليوم، زادك الله ثباتاً وقرباً.").font(.app(size: 14.5, weight: .bold)).foregroundColor(gold)
                            .fixedSize(horizontal: false, vertical: true)
                    } else {
                        HStack(spacing: 12) {
                            Text("أنجزتَ ").foregroundColor(.white) + Text(arNum(done)).foregroundColor(gold)
                            Text("بقي \(arNum(max(0, total - done)))").foregroundColor(soft)
                        }
                        .font(.app(size: 15, weight: .bold))
                        if let up {
                            (Text(up.due ? "حان وقت: " : "التالي: ").foregroundColor(soft) + Text(up.wird.title).bold().foregroundColor(.white)
                                + Text(up.at.map { " · " + Clock.clock($0, tz: s.tz) } ?? "").foregroundColor(soft))
                                .font(.app(size: 13)).lineLimit(1)
                        }
                    }
                }
                .multilineTextAlignment(.leading).lead().padding(.leading, 12).padding(.trailing, 8)
                if up != nil {
                    HStack(spacing: 2) {
                        Text("تابع").font(.app(size: 13.5, weight: .bold)).foregroundColor(dark)
                        Glyph(Ic.next, 16, dark)
                    }
                    .padding(.horizontal, 10).frame(minHeight: 40).background(RoundedRectangle(cornerRadius: 12).fill(sand))
                }
            }
            .padding(.horizontal, 12).padding(.top, 14).padding(.bottom, 12)
            .background(alignment: .top) { TilePattern(cell: 20, side: 10, color: Color(hex: 0xBF9855, alpha: 0.35), line: 0.8).frame(height: 20) }
            .background(alignment: .bottom) {
                GeometryReader { g in
                    let w = max(g.size.width, 206)
                    Glyph(Self.skyline, w, .black.opacity(0.25)).offset(x: (g.size.width - w) / 2, y: g.size.height - 70 * w / 400)
                }
            }
            .background(LinearGradient(colors: [Color(hex: 0x205C49), dark], startPoint: .top, endPoint: .bottom))
            .clipShape(RoundedRectangle(cornerRadius: 24))
            .shadow(color: p.shadowTone.opacity(p.dark ? 0 : 0.18), radius: 6, y: 3)
        }
        .buttonStyle(Pressable())
        .disabled(up == nil)
        .accessibilityElement(children: .combine)
        .accessibilityHint(up.map { "تابع إلى \($0.wird.title)" } ?? "")
        .onAppear { shown = to }
        .onChange(of: to) { shown = $0 }
    }
}

// MARK: - بطاقةُ الورد

struct WeekChip: View {
    @Environment(\.palette) private var p
    let text: String
    var body: some View {
        Text(text).font(.app(size: 12, weight: .bold)).foregroundColor(p.gold600).lineLimit(1)
            .padding(.horizontal, 6).background(RoundedRectangle(cornerRadius: 6).fill(p.gold500.opacity(0.15)))
    }
}

struct SmallMark: View {
    @Environment(\.palette) private var p
    let mark: Mark
    let text: String
    var size: CGFloat = 12.5
    var body: some View {
        HStack(spacing: 4) {
            Glyph(mark, 14, p.b600)
            Text(text).font(.app(size: size)).foregroundColor(p.b600).lineLimit(1)
        }
    }
}

struct WirdTick: View {
    @Environment(\.palette) private var p
    let done: Bool
    let line: Color
    let fill: Color
    var round = false

    private static let bold = Mark("M20 6 9 17l-5-5", stroke: 3)

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: round ? 14 : 8)
        ZStack {
            shape.fill(done ? p.primary : fill)
            if done { Glyph(Self.bold, 18, p.onPrimary) } else { shape.strokeBorder(line, lineWidth: 2) }
        }
        .frame(width: 28, height: 28)
    }
}

struct WirdCard: View {
    enum Status { case done, current, overdue, upcoming }

    @EnvironmentObject private var shell: Shell
    @Environment(\.palette) private var p
    let wird: Wird
    let status: Status
    let progress: Int
    /// يومٌ مضى: لا يُنبَّه إلى ما فات منه.
    let quiet: Bool
    let beads: Bool
    let open: Bool
    let flash: Bool
    let mark: () -> Void
    let toggle: () -> Void
    let count: () -> Void

    private let amber = Color(hex: 0xFBBF24)
    private let goldLine = Color(hex: 0xBF9855)

    var body: some View {
        let done = status == .done, late = status == .overdue && !quiet
        let time = wird.prayerAt.components(separatedBy: " · ").first ?? ""
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 4) {
                Button(action: mark) {
                    WirdTick(done: done,
                             line: status == .current ? goldLine : status == .overdue ? amber.opacity(0.8) : p.fill300,
                             fill: status == .overdue ? (p.dark ? amber.opacity(0.1) : Color(hex: 0xFFFBEB)) : p.surface)
                        .frame(width: 44, height: 44).contentShape(Rectangle())
                }
                .buttonStyle(Pressable())
                .accessibilityLabel((done ? "إلغاء تعليم" : "تعليم") + " «\(wird.title)»")
                .accessibilityAddTraits(done ? .isSelected : [])
                HStack(spacing: 8) {
                    Text(wird.title).font(.app(size: done ? 15.5 : 16, weight: .bold)).foregroundColor(done ? p.b700 : p.b800)
                        .fixedSize(horizontal: false, vertical: true).lead()
                    if done { Glyph(open ? Ic.up : Ic.down, 16, p.b500) }
                    else if !time.isEmpty { SmallMark(mark: Ic.clock, text: time, size: 13) }
                }
                .frame(minHeight: 44)
                .contentShape(Rectangle())
                .onTapGesture { done ? toggle() : mark() }
            }
            .padding(.leading, 4).padding(.trailing, 12).padding(.vertical, open ? 0 : 2)
            if open {
                details(done, late, time).padding(.leading, 52).padding(.trailing, 12).padding(.bottom, 9)
            }
        }
        .background(alignment: .bottomTrailing) {
            if open, let d = WirdLogic.decor[WirdLogic.kind(wird)] {
                Glyph(d, 72, (p.dark ? Color.white : p.b900).opacity(0.055)).offset(x: -4, y: 8)
            }
        }
        .background(flash ? goldLine.opacity(0.16) : .clear)
        .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
        .background(
            RoundedRectangle(cornerRadius: 16, style: .continuous).fill(p.surface.opacity(done ? 0.8 : 1))
                .shadow(color: p.shadowTone.opacity(status == .current && !p.dark ? 0.12 : 0), radius: 5, y: 2)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .stroke(flash || status == .current ? goldLine.opacity(0.75) : late ? amber.opacity(p.dark ? 0.3 : 0.6) : p.panelLine,
                        lineWidth: flash ? 3 : status == .current ? 2 : 1)
        )
    }

    @ViewBuilder
    private func details(_ done: Bool, _ late: Bool, _ time: String) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            if done && !time.isEmpty { SmallMark(mark: Ic.clock, text: time, size: 13) }
            let n = WirdLogic.countText(wird.target, wird.unit)
            if !n.isEmpty || wird.weekday >= 0 || status == .current || late {
                HStack(spacing: 10) {
                    if !n.isEmpty { Text(n).font(.app(size: 14, weight: .bold)).foregroundColor(p.b700) }
                    if wird.weekday >= 0 { WeekChip(text: "كلَّ \(Wird.days[wird.weekday])") }
                    if status == .current { Text("الوردُ الحاضر").font(.app(size: 14, weight: .bold)).foregroundColor(p.gold600) }
                    else if late { Text("لم يُعلَّم بعد").font(.app(size: 14, weight: .bold)).foregroundColor(p.dark ? amber : Color(hex: 0xB45309)) }
                }
                .lineLimit(1).minimumScaleFactor(0.85)
            }
            if !wird.prayer.isEmpty && wird.prayerAt.isEmpty {
                Text("سجّل مدينتك في حسابك ليظهر وقتها").font(.app(size: 12.5)).foregroundColor(p.b600)
            }
            if !wird.description.isEmpty {
                Text(wird.description).font(.app(size: 13.5)).foregroundColor(p.b600).lineSpacing(4).fixedSize(horizontal: false, vertical: true)
            }
            if progress > 0 && !done && wird.target > 0 {
                HStack(spacing: 8) {
                    PctTrack(value: Double(progress) / Double(wird.target), height: 6, fill: p.jade, bed: p.b100)
                    Text("\(arNum(progress))/\(arNum(wird.target))").font(.app(size: 12)).foregroundColor(p.b600)
                }
            }
            actions(done)
        }
        .lead()
    }

    /// النصُّ المقترنُ بتسجيلٍ يُفتح من صفحة الاستماع — فلا يتكرّر زرُّه.
    private var refs: [Ref] {
        let voiced = wird.refs.filter { $0.kind == "audio" && $0.hasText }
        return wird.refs.filter { r in
            !(r.kind == "text" && !voiced.isEmpty && (voiced.contains { $0.textId == r.id } || !voiced.contains { !$0.textId.isEmpty }))
        }
    }

    @ViewBuilder
    private func actions(_ done: Bool) -> some View {
        let refs = self.refs
        if !refs.isEmpty || (beads && !done) {
            Flow(spacing: 6, lineSpacing: 6) {
                ForEach(refs) { r in ref(r, refs.filter { $0.kind == r.kind }.count > 1 ? " · \(r.title)" : "") }
                if beads && !done {
                    act(Ic.hash, "المسبحة", p.dark ? p.jade : Color(hex: 0x0F5A45), p.dark ? p.jade.opacity(0.2) : Color(hex: 0xD7EEE4), count)
                }
            }
            .padding(.top, 2)
        }
    }

    private func ref(_ r: Ref, _ tail: String) -> some View {
        let quran = WirdLogic.kind(wird) == .quran
        let green = p.dark ? p.b700 : Color(hex: 0x1D5A45)
        let open = {
            if r.inside { shell.go(r.url) } else if let u = URL(string: r.url) { UIApplication.shared.open(u) }
        }
        if r.kind == "audio" {
            return act(Ic.headphones, "الاستماع" + tail, p.dark ? p.gold600 : Color(hex: 0x6E4F1C), p.dark ? p.gold500.opacity(0.15) : Color(hex: 0xF7EEDC), open)
        }
        if r.kind == "link" { return act(Ic.link, "فتح الرابط" + tail, p.sky800, p.azure, open) }
        if quran { return act(Ic.bookMarked, "فتح السورة" + tail, green, p.mint, open) }
        if r.kind == "pdf" { return act(Ic.fileText, "فتح الملف" + tail, p.sky800, p.azure, open) }
        return act(Ic.bookOpen, "قراءة الورد" + tail, green, p.mint, open)
    }

    private func act(_ mark: Mark, _ label: String, _ ink: Color, _ bg: Color, _ tap: @escaping () -> Void) -> some View {
        Button(action: tap) {
            HStack(spacing: 6) {
                Glyph(mark, 16, ink)
                Text(label).font(.app(size: 13, weight: .bold)).foregroundColor(ink).lineLimit(1)
            }
            .padding(.horizontal, 11).frame(minHeight: 36).frame(maxWidth: 220).fixedSize(horizontal: true, vertical: false)
            .background(RoundedRectangle(cornerRadius: 10).fill(bg))
            .tapArea(4)
        }
        .buttonStyle(Pressable())
    }
}

// MARK: - قطعٌ صغيرة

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
