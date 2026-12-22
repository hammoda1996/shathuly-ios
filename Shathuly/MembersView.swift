import SwiftUI

// MARK: - النموذج (`/api/app/v1/members`) — كـ`MembersData` في أندرويد

struct MemberRow: Identifiable, Hashable {
    let id: String
    let name: String
    let avatar: String
    let country: String
    let city: String
    let nationality: String
    let occupation: String
    let specialty: String
    let isAdmin: Bool
    let roomsOfficer: Bool
    let title: String
    let online: Bool
    let joinedAt: Date?
    let lastSeen: Date?
    var halaqa: String = ""
    var studyLevel: String = ""
    var hifz: Int = 0

    var place: String { [city, country].filter { !$0.isEmpty }.joined(separator: "، ") }

    /// ما يُبحث فيه.
    var haystack: String { [name, title, city, country, nationality, occupation, specialty, studyLevel, halaqa].joined(separator: " ") }

    /// كم يوماً غاب — و‎-1‎ لمن لم يدخل بعد (كـ`daysAway` في الموقع).
    var daysAway: Int {
        guard let s = lastSeen else { return -1 }
        return Int(Date().timeIntervalSince(s) / 86400)
    }

    var badge: String { !title.isEmpty ? title : isAdmin ? "مشرف" : roomsOfficer ? "مسؤول المذاكرات" : "" }

    static func parseList(_ o: JSON) -> [MemberRow] {
        o.arr("members").compactMap { m in
            let id = m.str("id")
            if id.isEmpty { return nil }
            return MemberRow(
                id: id, name: m.str("full_name"), avatar: m.str("avatar_url"),
                country: m.str("country"), city: m.str("city"),
                nationality: m.str("nationality"), occupation: m.str("occupation"),
                specialty: m.str("specialty"), isAdmin: m.bool("is_admin"),
                roomsOfficer: m.bool("rooms_officer"), title: m.str("title"),
                online: m.bool("online"), joinedAt: Clock.parse(m.str("created_at")),
                lastSeen: Clock.parse(m.str("last_seen")),
                halaqa: m.str("halaqa"), studyLevel: m.str("study_level"),
                hifz: m.isNull("hifz_juz") ? 0 : m.int("hifz_juz")
            )
        }
    }
}

/// توحيدُ الكتابة العربيّة للبحث والمقارنة — كـ`Arabic.kt` (الهمزات والياء والتاء المربوطة والتشكيل).
enum Arabic {
    /// حرفاً حرفاً لا مقطعاً مقطعاً: فالحرفُ بحركته مقطعٌ واحدٌ في سويفت، وكان المشكولُ لا يُوجد في البحث.
    static func normalize(_ s: String) -> String {
        var out = String.UnicodeScalarView()
        var gap = false
        for u in s.unicodeScalars {
            var v = u.value
            switch v {
            case 0x06CC, 0x06CD, 0x06D0, 0x0649, 0x0626: v = 0x064A
            case 0x06A9, 0x06AA: v = 0x0643
            case 0x06BE, 0x06C1, 0xFEE9, 0x0629: v = 0x0647
            case 0x0622, 0x0623, 0x0625, 0x0671, 0x0672, 0x0673: v = 0x0627
            case 0x0624: v = 0x0648
            case 0x064B...0x065F, 0x0670, 0x0640: continue
            case 0x0660...0x0669: v = v - 0x0660 + 0x30
            case 0x06F0...0x06F9: v = v - 0x06F0 + 0x30
            default: break
            }
            guard let c = Unicode.Scalar(v) else { continue }
            if c.properties.isWhitespace { gap = !out.isEmpty; continue }
            if gap { out.append(" "); gap = false }
            out.append(c)
        }
        return String(out).lowercased()
    }

    static func less(_ a: String, _ b: String) -> Bool { normalize(a) < normalize(b) }

    static func same(_ a: String, _ b: String) -> Bool { normalize(a) == normalize(b) }
    static func contains(_ text: String, _ needle: String) -> Bool {
        needle.isEmpty || normalize(text).contains(normalize(needle))
    }

    /// القيمُ الموجودةُ فعلاً — لكلّ صيغةٍ موحَّدةٍ كتابةٌ واحدة، مرتَّبةً.
    static func unique(_ values: [String]) -> [String] {
        var seen: [String: String] = [:]
        for v in values where !v.trimmingCharacters(in: .whitespaces).isEmpty {
            let k = normalize(v)
            if seen[k] == nil { seen[k] = v.trimmingCharacters(in: .whitespaces) }
        }
        return seen.values.sorted { normalize($0) < normalize($1) }
    }
}

// MARK: - الشاشة

enum Mi {
    static let sort = Mark("M4 6h10M4 12h7M4 18h4M18 4v16M15 17l3 3 3-3")
    static let shield = Mark("M20 13c0 5-3.5 7.5-7.7 9a1 1 0 0 1-.6 0C7.5 20.5 4 18 4 13V6a1 1 0 0 1 1-1c2 0 4.5-1.2 6.2-2.7a1.2 1.2 0 0 1 1.6 0C14.5 3.8 17 5 19 5a1 1 0 0 1 1 1ZM9 12l2 2 4-4")
    static let pin = Mark("M20 10c0 5-5.5 10.2-7.4 11.8a1 1 0 0 1-1.2 0C9.5 20.2 4 15 4 10a8 8 0 0 1 16 0M15 10a3 3 0 1 1-6 0 3 3 0 0 1 6 0")
    static let work = Mark("M16 20V4a2 2 0 0 0-2-2h-4a2 2 0 0 0-2 2v16M4 6h16a2 2 0 0 1 2 2v10a2 2 0 0 1-2 2H4a2 2 0 0 1-2-2V8a2 2 0 0 1 2-2")
    static let reset = Mark("M3 12a9 9 0 1 0 9-9 9.75 9.75 0 0 0-6.74 2.74L3 8M3 3v5h5")
    static let chart = Mark("M3 3v16a2 2 0 0 0 2 2h16M18 17V9M13 17V5M8 17v-3")
}

/// تصفيةُ الأعضاء — كـ`MemberFilters` في أندرويد.
struct MemberFilters: Equatable {
    var online = false
    var role = ""
    var country = ""
    var city = ""
    var occupation = ""
    var halaqa = ""
    var specialty = ""
    var nationality = ""
    var seen = 0
    var minHifz = 0
    var missing = false

    var active: Int {
        [country, city, occupation, halaqa, specialty, nationality].filter { !$0.isEmpty }.count
            + (seen != 0 ? 1 : 0) + (minHifz > 0 ? 1 : 0) + (missing ? 1 : 0) + (!role.isEmpty && role != "sup" ? 1 : 0)
    }

    typealias Pick = Lib.Pick
    static let sorts = [Pick(id: "alpha", label: "بالاسم"), Pick(id: "seen", label: "آخر نشاط"), Pick(id: "new", label: "الأحدث انضماماً"),
                        Pick(id: "online", label: "المتّصلون أوّلاً"), Pick(id: "away", label: "الأطول غياباً")]
    static let roles = [Pick(id: "", label: "الجميع"), Pick(id: "sup", label: "المشرفون كلّهم"), Pick(id: "admin", label: "المشرفون"),
                        Pick(id: "officer", label: "مسؤولو المذاكرات"), Pick(id: "member", label: "الأعضاء")]
    static let seens: [(Int, String)] = [
        (0, "الكلّ"), (-1, "ظهر اليوم"), (-7, "ظهر هذا الأسبوع"), (-30, "ظهر هذا الشهر"),
        (3, "غاب ٣ أيّامٍ فأكثر"), (7, "غاب أسبوعاً فأكثر"), (30, "غاب شهراً فأكثر"), (90, "غاب ٣ أشهرٍ فأكثر"),
    ]
    static let hifzes: [(Int, String)] = [(0, "الكلّ"), (1, "جزءٌ فأكثر"), (5, "خمسةٌ فأكثر"), (10, "عشرةٌ فأكثر"), (30, "القرآن كلّه")]

    static func missing(_ m: MemberRow) -> [String] {
        var out: [String] = []
        if m.avatar.isEmpty { out.append("صورة") }
        if m.country.isEmpty || m.city.isEmpty { out.append("مكان") }
        if m.nationality.isEmpty { out.append("جنسيّة") }
        if m.occupation.isEmpty && m.studyLevel.isEmpty && m.specialty.isEmpty { out.append("عمل") }
        return out
    }

    private static func fits(_ value: String, _ want: String) -> Bool { want.isEmpty || Arabic.same(value, want) }

    func apply(_ all: [MemberRow], _ q: String) -> [MemberRow] {
        let term = Arabic.normalize(q)
        return all.filter { m in
            if online && !m.online { return false }
            switch role {
            case "sup": if !m.sup { return false }
            case "admin": if !m.isAdmin { return false }
            case "officer": if !m.roomsOfficer { return false }
            case "member": if m.sup { return false }
            default: break
            }
            guard Self.fits(m.country, country), Self.fits(m.city, city), Self.fits(m.occupation, occupation) else { return false }
            guard Self.fits(m.halaqa, halaqa), Self.fits(m.specialty, specialty) else { return false }
            if !nationality.isEmpty && !Arabic.contains(m.nationality, nationality) { return false }
            if m.hifz < minHifz || (missing && Self.missing(m).isEmpty) { return false }
            let d = m.daysAway
            if seen > 0 && !(d < 0 || d >= seen) { return false }
            if seen < 0 && (d < 0 || d > -seen) { return false }
            return term.isEmpty || Arabic.normalize(m.haystack).contains(term)
        }
    }

    static func sorted(_ list: [MemberRow], _ by: String) -> [MemberRow] {
        func at(_ m: MemberRow) -> Double { m.online ? .infinity : m.lastSeen?.timeIntervalSince1970 ?? -.infinity }
        return list.map { ($0, Arabic.normalize($0.name)) }.sorted { a, b in
            switch by {
            case "new":
                let x = a.0.joinedAt ?? .distantPast, y = b.0.joinedAt ?? .distantPast
                return x == y ? a.1 < b.1 : x > y
            case "online": return a.0.online == b.0.online ? a.1 < b.1 : a.0.online
            case "seen", "away":
                let x = at(a.0), y = at(b.0)
                return x == y ? a.1 < b.1 : by == "seen" ? x > y : x < y
            default: return a.1 < b.1
            }
        }.map(\.0)
    }

    static func word(_ n: Int) -> String {
        switch n {
        case 0: return "لا أحد"
        case 1: return "عضوٌ واحد"
        case 2: return "عضوان"
        default: return (3...10).contains(n % 100) ? "\(arNum(n)) أعضاء" : "\(arNum(n)) عضواً"
        }
    }
}

extension MemberRow {
    var sup: Bool { isAdmin || roomsOfficer }

    /// «آخر ظهور قبل ٥ د» — وبالتاريخ بعد أسبوع.
    var seenText: String {
        if online { return "متّصل" }
        guard let at = lastSeen else { return "لم يدخل بعد" }
        let now = Clock.now(), min = Int(now.timeIntervalSince(at) / 60)
        let t: String
        if min < 1 { t = "الآن" }
        else if min < 60 { t = "قبل \(arNum(min)) د" }
        else if min < 24 * 60 { t = "قبل \(arNum(min / 60)) س" }
        else {
            let cal = Calendar.current
            let days = cal.dateComponents([.day], from: cal.startOfDay(for: at), to: cal.startOfDay(for: now)).day ?? 0
            if days <= 1 { t = "أمس" } else if days == 2 { t = "قبل يومين" } else if days < 7 { t = "قبل \(arNum(days)) أيّام" }
            else {
                let f = DateFormatter()
                f.locale = Locale(identifier: "ar_EG@numbers=arab")
                f.dateFormat = cal.component(.year, from: at) == cal.component(.year, from: now) ? "d MMM" : "d MMM yy"
                t = f.string(from: at)
            }
        }
        return "آخر ظهور \(t)"
    }
}

/// دليلُ الأعضاء أصليّاً — كصفحة الموقع و`MembersScreen.kt`: بحثٌ وترتيبٌ وتصفية، ورقاقاتٌ سريعة، وبطاقةٌ لكلّ عضو.
struct MembersView: View {
    @EnvironmentObject private var repo: Repo
    @EnvironmentObject private var shell: Shell
    @Environment(\.palette) private var p
    @State private var q = ""
    @State private var f = MemberFilters()
    @State private var sort = "alpha"
    @State private var filtering = false
    @State private var guiding = false

    private var isAdmin: Bool { shell.isAdmin || repo.snap?.isAdmin == true }
    private let green = Color(hex: 0x10B981)

    var body: some View {
        let all = repo.members ?? []
        let list = MemberFilters.sorted(f.apply(all, q), sort)
        ScrollViewReader { reader in
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 6) {
                    head(all).id("top")
                    tools(all)
                    quick(all)
                    active
                    if repo.members != nil && (!q.isEmpty || f.online || !f.role.isEmpty || f.active > 0) {
                        HStack {
                            Text(list.isEmpty ? "لا أحد بهذه الشروط" : "\(MemberFilters.word(list.count)) من \(arNum(all.count))").font(.app(size: 13)).foregroundColor(p.b600).lead()
                            resetButton
                        }
                    }
                    if repo.members == nil {
                        if repo.membersError.isEmpty { Bones(n: 8) } else {
                            VStack(spacing: 16) {
                                Text("تعذّر جلب الأعضاء").font(.app(size: 14)).foregroundColor(p.b700)
                                SolidButton(label: "أعد المحاولة") { Task { await repo.refreshMembers() } }
                            }
                            .frame(maxWidth: .infinity).padding(.vertical, 40).flat()
                        }
                    } else if list.isEmpty {
                        VStack(spacing: 16) {
                            Glyph(Ic.users, 32, p.b400)
                            Text(f.online && q.isEmpty && f.active == 0 ? "لا أحد متّصلٌ الآن." : "لا يوجد أعضاء مطابقون — جرّب كلمةً أقصر أو خفّف التصفية.")
                                .font(.app(size: 14)).foregroundColor(p.b700).multilineTextAlignment(.center).lineSpacing(5)
                            resetButton
                        }
                        .frame(maxWidth: .infinity).padding(.horizontal, 24).padding(.vertical, 40).flat()
                    } else {
                        ForEach(list) { card($0) }
                    }
                }
                .padding(.horizontal, 16)
                .padding(.top, 12).padding(.bottom, 24)
                .frame(maxWidth: 720)
                .frame(maxWidth: .infinity)
            }
            .onChange(of: f) { _ in reader.scrollTo("top", anchor: .top) }
            .onChange(of: sort) { _ in reader.scrollTo("top", anchor: .top) }
        }
        .scrollDismissesKeyboard(.immediately)
        .background(PageBg())
        .refreshable { await repo.refreshMembers() }
        .task { await repo.refreshMembersIfStale() }
        .sheet(isPresented: $filtering) {
            MemberFilterSheet(all: all, q: q, admin: isAdmin, x: f, by: sort) { f = $0; sort = $1 }
                .environment(\.palette, p)
        }
        .sheet(isPresented: $guiding) {
            MemberGuide(all: all, shown: list) { q = ""; f = $0; sort = $1 }
                .environment(\.palette, p)
        }
    }

    private func reset() { q = ""; f = MemberFilters() }

    private var resetButton: some View {
        Button(action: reset) {
            HStack(spacing: 6) {
                Glyph(Mi.reset, 16, p.b700)
                Text("إعادة الضبط").font(.app(size: 13, weight: .bold)).foregroundColor(p.b700)
            }
            .padding(.horizontal, 8).frame(minHeight: 36).tapArea(4)
        }
        .buttonStyle(Pressable())
    }

    private func head(_ all: [MemberRow]) -> some View {
        HStack(spacing: 8) {
            Text("أعضاء \(Site.name)").font(.display(size: 17)).foregroundColor(p.b800).lineLimit(1)
            if !all.isEmpty {
                Text(arNum(all.count)).font(.app(size: 13, weight: .bold)).foregroundColor(p.b800)
                    .padding(.horizontal, 8).padding(.vertical, 2).background(Capsule().fill(p.b100))
            }
            Spacer(minLength: 0)
            if isAdmin && !all.isEmpty { square(Mi.chart, "دليل المشرفين", false, height: 40) { guiding = true } }
        }
        .frame(minHeight: 40)
    }

    private func square(_ mark: Mark, _ label: String, _ on: Bool, height: CGFloat = 44, _ tap: @escaping () -> Void) -> some View {
        Button(action: tap) { squareFace(mark, on, height) }.buttonStyle(Pressable()).accessibilityLabel(label)
    }

    private func squareFace(_ mark: Mark, _ on: Bool, _ height: CGFloat = 44) -> some View {
        Glyph(mark, 18, on ? .white : p.b700).frame(width: 40, height: height)
            .flat(on ? p.primary : p.surface, radius: 12, line: on ? p.primary : p.sand200.opacity(0.7))
            .tapArea(2)
    }

    private func tools(_ all: [MemberRow]) -> some View {
        HStack(spacing: 8) {
            HStack(spacing: 8) {
                Glyph(Ic.search, 16, p.b600)
                TextField("ابحث عن عضو...", text: $q).font(.app(size: 16)).foregroundColor(p.b800).submitLabel(.search).autocorrectionDisabled()
                if !q.isEmpty { GlyphButton(Ic.close, "امسح البحث", size: 16, box: 36, color: p.b600) { q = "" } }
            }
            .padding(.leading, 12).padding(.trailing, 4).frame(height: 44)
            .flat(radius: 12, line: p.sand200.opacity(0.7))
            Menu {
                Picker("الترتيب", selection: $sort) { ForEach(MemberFilters.sorts) { Text($0.label).tag($0.id) } }
            } label: { squareFace(Mi.sort, sort != "alpha") }
                .accessibilityLabel("ترتيب الأعضاء: \(MemberFilters.sorts.first { $0.id == sort }?.label ?? "")")
            square(Li.sliders, f.active > 0 ? "تصفية — \(arNum(f.active)) مفعّلة" : "تصفية متقدّمة", f.active > 0) { filtering = true }
                .overlay(alignment: .topTrailing) {
                    if f.active > 0 {
                        Text(arNum(f.active)).font(.app(size: 11, weight: .bold)).foregroundColor(Color(hex: 0x1F4233)).frame(width: 20, height: 20)
                            .background(Circle().fill(p.gold500)).overlay(Circle().stroke(p.surface, lineWidth: 2)).offset(x: 4, y: -4)
                            .allowsHitTesting(false).accessibilityHidden(true)
                    }
                }
        }
    }

    private func quick(_ all: [MemberRow]) -> some View {
        let online = all.filter(\.online).count
        return Flow(spacing: 6, lineSpacing: 6) {
            chip("الكلّ", Ic.users, !f.online && f.role != "sup") { f.online = false; f.role = "" }
            chip("متّصلون الآن" + (online > 0 ? " \(arNum(online))" : ""), nil, f.online) { f.online.toggle() }
            chip("المشرفون \(arNum(all.filter(\.sup).count))", Mi.shield, f.role == "sup") { f.role = f.role == "sup" ? "" : "sup" }
        }
        .padding(.vertical, 2)
    }

    private func chip(_ label: String, _ mark: Mark?, _ on: Bool, _ tap: @escaping () -> Void) -> some View {
        Button(action: tap) {
            HStack(spacing: 6) {
                if let mark { Glyph(mark, 14, on ? .white : p.b700) } else { Circle().fill(on ? .white : green).frame(width: 8, height: 8) }
                Text(label).font(.app(size: 13, weight: .bold)).foregroundColor(on ? .white : p.b700).lineLimit(1)
            }
            .padding(.horizontal, 10).frame(height: 36)
            .flat(on ? p.primary : p.surface, radius: 18, line: on ? p.primary : p.sand200.opacity(0.7))
            .tapArea(4)
        }
        .buttonStyle(Pressable())
        .accessibilityAddTraits(on ? .isSelected : [])
    }

    private struct Tag: Identifiable {
        let id: String
        let off: () -> Void
    }

    private var tags: [Tag] {
        var out: [Tag] = []
        func add(_ s: String, _ off: @escaping () -> Void) { out.append(Tag(id: s, off: off)) }
        if !f.role.isEmpty && f.role != "sup" { add(MemberFilters.roles.first { $0.id == f.role }?.label ?? "") { f.role = "" } }
        if !f.country.isEmpty { add(f.country) { f.country = ""; f.city = "" } }
        if !f.city.isEmpty { add(f.city) { f.city = "" } }
        if !f.occupation.isEmpty { add(f.occupation) { f.occupation = "" } }
        if !f.halaqa.isEmpty { add("حلقة \(f.halaqa)") { f.halaqa = "" } }
        if !f.specialty.isEmpty { add(f.specialty) { f.specialty = "" } }
        if !f.nationality.isEmpty { add(f.nationality) { f.nationality = "" } }
        if f.seen != 0 { add(MemberFilters.seens.first { $0.0 == f.seen }?.1 ?? "") { f.seen = 0 } }
        if f.minHifz > 0 { add("الحفظ: " + (MemberFilters.hifzes.first { $0.0 == f.minHifz }?.1 ?? "")) { f.minHifz = 0 } }
        if f.missing { add("ملفُّه ناقص") { f.missing = false } }
        if sort != "alpha" { add("الترتيب: " + (MemberFilters.sorts.first { $0.id == sort }?.label ?? "")) { sort = "alpha" } }
        return out
    }

    @ViewBuilder
    private var active: some View {
        let on = tags
        if !on.isEmpty {
            Flow(spacing: 8, lineSpacing: 8) {
                ForEach(on) { t in
                    Button(action: t.off) {
                        HStack(spacing: 6) {
                            Text(t.id).font(.app(size: 13, weight: .bold)).foregroundColor(p.b800).lineLimit(1)
                            Glyph(Ic.close, 14, p.b800)
                        }
                        .padding(.leading, 14).padding(.trailing, 10).frame(height: 36).background(Capsule().fill(p.b100)).tapArea(4)
                    }
                    .buttonStyle(Pressable())
                    .accessibilityLabel("ارفع: \(t.id)")
                }
            }
        }
    }

    private func card(_ m: MemberRow) -> some View {
        Button { shell.go("/members/\(m.id)") } label: {
            HStack(spacing: 12) {
                Face(name: m.name.isEmpty ? "عضو" : m.name, url: m.avatar, size: 44, online: m.online)
                VStack(alignment: .leading, spacing: 0) {
                    HStack(alignment: .top, spacing: 6) {
                        Text(m.name.isEmpty ? "عضو" : m.name).font(.app(size: 15, weight: .bold)).foregroundColor(p.b800).lineLimit(2)
                        if !m.badge.isEmpty {
                            Glyph(Mi.shield, 14, p.gold600).padding(3).background(RoundedRectangle(cornerRadius: 6).fill(p.gold500.opacity(0.15)))
                        }
                    }
                    second(m)
                    HStack(spacing: 4) {
                        if m.online { Circle().fill(green).frame(width: 8, height: 8) } else { Glyph(Ic.clock, 12, p.b500) }
                        Text(m.seenText).font(.app(size: 12, weight: m.online ? .bold : .regular))
                            .foregroundColor(m.online ? Color(hex: p.dark ? 0x34D399 : 0x047857) : p.b500).lineLimit(1)
                    }
                    if f.missing {
                        Flow(spacing: 4, lineSpacing: 4) {
                            Text("ينقصه:").font(.app(size: 11)).foregroundColor(p.b600)
                            ForEach(MemberFilters.missing(m), id: \.self) {
                                Text($0).font(.app(size: 11, weight: .bold)).foregroundColor(p.errFg).padding(.horizontal, 6)
                                    .background(RoundedRectangle(cornerRadius: 4).fill(p.errBg))
                            }
                        }
                        .padding(.top, 4)
                    }
                }
                .multilineTextAlignment(.leading).lead()
                Glyph(Ic.chevron, 16, p.b400)
            }
            .padding(.leading, 12).padding(.trailing, 8).padding(.vertical, 8).frame(minHeight: 60)
            .flat(radius: 15)
        }
        .buttonStyle(Pressable())
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isButton)
    }

    @ViewBuilder
    private func second(_ m: MemberRow) -> some View {
        if !m.badge.isEmpty {
            (Text(m.badge).bold().foregroundColor(p.gold600) + Text(m.occupation.isEmpty ? "" : " · \(m.occupation)").foregroundColor(p.b600))
                .font(.app(size: 13)).lineLimit(1)
        } else if !m.occupation.isEmpty || !m.place.isEmpty {
            HStack(spacing: 4) {
                Glyph(m.occupation.isEmpty ? Mi.pin : Mi.work, 12, p.b600)
                Text(m.occupation.isEmpty ? m.place : m.occupation).font(.app(size: 13)).foregroundColor(p.b600).lineLimit(1)
            }
        } else {
            Text("عضوٌ في الملتقى").font(.app(size: 13)).foregroundColor(p.b600)
        }
    }
}

// MARK: - نافذتا التصفية ودليلِ المشرفين

private struct MemberFilterSheet: View {
    @Environment(\.palette) private var p
    @Environment(\.dismiss) private var dismiss
    let all: [MemberRow]
    let q: String
    let admin: Bool
    @State var x: MemberFilters
    @State var by: String
    let done: (MemberFilters, String) -> Void

    init(all: [MemberRow], q: String, admin: Bool, x: MemberFilters, by: String, done: @escaping (MemberFilters, String) -> Void) {
        self.all = all
        self.q = q
        self.admin = admin
        _x = State(initialValue: x)
        _by = State(initialValue: by)
        self.done = done
    }

    var body: some View {
        SheetBox(title: "التصفية والترتيب", foot: AnyView(foot)) {
            Group {
                title("الترتيب", first: true)
                choices(MemberFilters.sorts, $by)
                title("الصفة")
                choices(MemberFilters.roles, $x.role)
            }
            Group {
                pick("الدولة", "كلّ الدول", $x.country, Arabic.unique(all.map(\.country)))
                    .onChange(of: x.country) { _ in x.city = "" }
                pick("المدينة", "كلّ المدن", $x.city, Arabic.unique(all.filter { x.country.isEmpty || Arabic.same($0.country, x.country) }.map(\.city)))
                pick("العمل", "كلّ الأعمال", $x.occupation, Arabic.unique(all.map(\.occupation)))
                pick("الحلقة", "كلّ الحلقات", $x.halaqa, Arabic.unique(all.map(\.halaqa)))
                pick("التخصّص", "كلّ التخصّصات", $x.specialty, Arabic.unique(all.map(\.specialty)))
                pick("الجنسيّة", "كلّ الجنسيّات", $x.nationality, Arabic.unique(all.flatMap { $0.nationality.components(separatedBy: "، ") }))
                select("آخر ظهور", MemberFilters.seens, $x.seen)
                select("الحفظ", MemberFilters.hifzes, $x.minHifz)
            }
            if admin {
                Toggle(isOn: $x.missing) {
                    Text("مَن ملفُّه ناقص وحدَهم (للمشرفين)").font(.app(size: 14, weight: .bold)).foregroundColor(p.b800)
                }
                .tint(p.fill600).padding(.top, 20)
            }
        }
    }

    private var foot: some View {
        let n = x.apply(all, q).count
        return HStack(spacing: 8) {
            OutlineButton(label: "إعادة الضبط", mark: Mi.reset, wide: false) {
                x = MemberFilters(online: x.online)
                by = "alpha"
            }
            SolidButton(label: n > 0 ? "اعرض \(MemberFilters.word(n))" : "لا أحد بهذه الشروط", height: 48, wide: true) {
                done(x, by)
                dismiss()
            }
        }
    }

    private func title(_ t: String, first: Bool = false) -> some View {
        Text(t).font(.app(size: 14, weight: .bold)).foregroundColor(p.b800).padding(.top, first ? 0 : 20).padding(.bottom, 8)
    }

    private func choices(_ list: [Lib.Pick], _ at: Binding<String>) -> some View {
        Flow(spacing: 8, lineSpacing: 8) {
            ForEach(list) { c in Choice(label: c.label, on: at.wrappedValue == c.id) { at.wrappedValue = c.id } }
        }
    }

    private func box(_ now: String) -> some View {
        HStack {
            Text(now).font(.app(size: 14)).foregroundColor(p.b800).lineLimit(1)
            Spacer()
            Glyph(Ic.down, 18, p.b600)
        }
        .padding(.horizontal, 14).frame(minHeight: 48).flat(radius: 12, line: p.b200)
    }

    @ViewBuilder
    private func pick(_ t: String, _ none: String, _ value: Binding<String>, _ options: [String]) -> some View {
        if options.count >= 2 || !value.wrappedValue.isEmpty {
            VStack(alignment: .leading, spacing: 6) {
                Text(t).font(.app(size: 14, weight: .bold)).foregroundColor(p.b800)
                Menu {
                    Picker(t, selection: value) {
                        Text(none).tag("")
                        ForEach(options, id: \.self) { Text($0).tag($0) }
                    }
                } label: { box(value.wrappedValue.isEmpty ? none : value.wrappedValue) }
                    .accessibilityLabel("\(t): \(value.wrappedValue.isEmpty ? none : value.wrappedValue)")
            }
            .padding(.top, 16)
        }
    }

    private func select(_ t: String, _ list: [(Int, String)], _ at: Binding<Int>) -> some View {
        let now = list.first { $0.0 == at.wrappedValue }?.1 ?? ""
        return VStack(alignment: .leading, spacing: 6) {
            Text(t).font(.app(size: 14, weight: .bold)).foregroundColor(p.b800)
            Menu {
                Picker(t, selection: at) { ForEach(Array(list.enumerated()), id: \.offset) { _, s in Text(s.1).tag(s.0) } }
            } label: { box(now) }
                .accessibilityLabel("\(t): \(now)")
        }
        .padding(.top, 16)
    }
}

private struct MemberGuide: View {
    @Environment(\.palette) private var p
    @Environment(\.dismiss) private var dismiss
    let all: [MemberRow]
    let shown: [MemberRow]
    let go: (MemberFilters, String) -> Void

    private struct Land: Identifiable { let id: String; let n: Int }

    private var lands: [Land] {
        Array(Arabic.unique(all.map(\.country)).map { c in Land(id: c, n: all.filter { Arabic.same($0.country, c) }.count) }
            .sorted { $0.n > $1.n }.prefix(12))
    }

    var body: some View {
        SheetBox(title: "دليل المشرفين") {
            HStack(spacing: 10) {
                stat(all.count, "عضواً — الأحدثُ أوّلاً", MemberFilters(), "new")
                stat(all.filter { $0.daysAway >= 30 }.count, "لم يدخل منذ شهرٍ فأكثر", MemberFilters(seen: 30), "away")
                stat(all.filter { !MemberFilters.missing($0).isEmpty }.count, "ملفُّه ناقص", MemberFilters(missing: true), "alpha")
            }
            .fixedSize(horizontal: false, vertical: true)
            Text("توزّعُ الأعضاء على البلدان").font(.app(size: 14, weight: .bold)).foregroundColor(p.b800).padding(.top, 20).padding(.bottom, 8)
            Flow(spacing: 8, lineSpacing: 8) {
                ForEach(lands) { c in Choice(label: "\(c.id) · \(arNum(c.n))", on: false, height: 40) { pick(MemberFilters(country: c.id), "alpha") } }
            }
            OutlineButton(label: "تنزيل القائمة الظاهرة جدولاً (\(arNum(shown.count)))") { export() }.padding(.top, 20)
        }
    }

    private func pick(_ f: MemberFilters, _ by: String) {
        dismiss()
        go(f, by)
    }

    private func stat(_ n: Int, _ label: String, _ f: MemberFilters, _ by: String) -> some View {
        Button { pick(f, by) } label: {
            VStack(alignment: .leading, spacing: 0) {
                Text(arNum(n)).font(.display(size: 20)).foregroundColor(p.b800)
                Text(label).font(.app(size: 12)).foregroundColor(p.b600).multilineTextAlignment(.leading)
            }
            .padding(12).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading).flat(p.sand50)
        }
        .buttonStyle(Pressable())
    }

    private func export() {
        func day(_ d: Date?) -> String { d.map { String(Clock.stamp($0).prefix(10)) } ?? "" }
        func hifz(_ n: Int) -> String {
            switch n {
            case ..<1: return "لم يتم التحديد"
            case 1: return "جزء واحد"
            case 2: return "جزءان"
            case 3...10: return "\(n) أجزاء"
            case 30...: return "القرآن كاملاً"
            default: return "\(n) جزءاً"
            }
        }
        var rows = [["الاسم", "الدولة", "المدينة", "الجنسيّة", "المهنة", "التخصّص", "المستوى", "الحفظ", "الانضمام", "آخر ظهور"]]
        for m in shown {
            rows.append([m.name, m.country, m.city, m.nationality, m.occupation, m.specialty, m.studyLevel, hifz(m.hifz), day(m.joinedAt), day(m.lastSeen)])
        }
        let csv = "\u{FEFF}" + rows.map { r in
            r.map { "\"" + $0.replacingOccurrences(of: "\"", with: "\"\"") + "\"" }.joined(separator: ",")
        }.joined(separator: "\n")
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("members.csv")
        do {
            try csv.write(to: url, atomically: true, encoding: .utf8)
            dismiss()
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) { shareItems([url]) }
        } catch { Toast.show("تعذّر إعدادُ الجدول") }
    }
}

struct FilterChip: View {
    @Environment(\.palette) private var p
    let label: String
    let on: Bool
    var icon: String = "chevron.down"

    var body: some View {
        HStack(spacing: 4) {
            Text(label).font(.app(size: 12, weight: .semibold)).lineLimit(1)
            if !icon.isEmpty { Image(systemName: icon).font(.app(size: 9, weight: .bold)) }
        }
        .foregroundColor(on ? .white : p.b700)
        .padding(.horizontal, 12).padding(.vertical, 7)
        .background(Capsule().fill(on ? p.primary : p.surface))
        .overlay(Capsule().stroke(on ? .clear : p.b100, lineWidth: 1))
    }
}
