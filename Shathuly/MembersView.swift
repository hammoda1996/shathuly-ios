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

/// الأعضاءُ أصليّةً — على صورة صفحة الموقع: «أعضاء شاذلي حلب» وعددُهم، وبطاقةُ تصفيةٍ
/// (بحثٌ، والدولةُ والمدينة، والترتيب، والمتّصلون، والمشرفون، وتصفيةٌ أوسع)، ثمّ بطاقاتُ الأعضاء.
struct MembersView: View {
    @EnvironmentObject private var repo: Repo
    @EnvironmentObject private var shell: Shell
    @Environment(\.palette) private var p
    @State private var q = ""
    @State private var country = ""
    @State private var city = ""
    @State private var onlyOnline = false
    @State private var onlyAdmins = false
    @State private var sort = "alpha"
    @State private var more = false
    @State private var specialty = ""
    @State private var occupation = ""
    @State private var nationality = ""
    @State private var seen = 0
    @State private var minHifz = 0

    private var isAdmin: Bool { shell.isAdmin || repo.snap?.isAdmin == true }

    private static let sorts: [(String, String)] = [
        ("alpha", "بالحروف"), ("new", "الأحدث انضماماً"), ("online", "المتّصلون أوّلاً"),
        ("seen", "آخر ظهور: الأقربُ أوّلاً"), ("away", "آخر ظهور: الأبعدُ أوّلاً"),
    ]
    private static let seens: [(Int, String)] = [
        (0, "آخرُ ظهور: الكلّ"), (-1, "ظهر اليوم"), (-7, "ظهر هذا الأسبوع"), (-30, "ظهر هذا الشهر"),
        (3, "غاب ٣ أيّامٍ فأكثر"), (7, "غاب أسبوعاً فأكثر"), (30, "غاب شهراً فأكثر"), (90, "غاب ٣ أشهرٍ فأكثر"),
    ]
    private static let hifzes: [(Int, String)] = [
        (0, "الحفظ: الكلّ"), (1, "جزءٌ فأكثر"), (5, "خمسةٌ فأكثر"), (10, "عشرةٌ فأكثر"), (30, "القرآن كلّه"),
    ]

    var body: some View {
        let all = repo.members ?? []
        let list = filtered(all)
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 12) {
                HStack(alignment: .firstTextBaseline) {
                    Text("أعضاء \(Site.name)").font(.display(size: 20, weight: .bold)).foregroundColor(p.b800)
                    Spacer()
                    Text("\(list.count) عضو").font(.app(size: 12)).foregroundColor(p.b500)
                }
                filters(all)
                if repo.members == nil {
                    EmptyCard(text: repo.membersError.isEmpty ? "جارٍ الجلب…" : "\(repo.membersError) — اسحب الشاشةَ للأسفل لتُعاد المحاولة")
                } else if list.isEmpty {
                    EmptyCard(text: "لا أحدَ يوافق بحثك.")
                } else {
                    ForEach(list) { m in card(m) }
                }
                StatusLine().padding(.top, 8)
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 16)
            .frame(maxWidth: 720)
            .frame(maxWidth: .infinity)
        }
        .scrollDismissesKeyboard(.interactively)
        .background(PageBg())
        .refreshable { await repo.refreshMembers() }
        .task { await repo.refreshMembersIfStale() }
    }

    private var anyFilter: Bool {
        !q.isEmpty || !country.isEmpty || !city.isEmpty || onlyOnline || onlyAdmins
            || !specialty.isEmpty || !occupation.isEmpty || !nationality.isEmpty || seen != 0 || minHifz != 0
    }

    private func clearAll() {
        q = ""; country = ""; city = ""; onlyOnline = false; onlyAdmins = false
        specialty = ""; occupation = ""; nationality = ""; seen = 0; minHifz = 0
    }

    private func filters(_ all: [MemberRow]) -> some View {
        let countries = Arabic.unique(all.map(\.country))
        let cities = Arabic.unique(all.filter { country.isEmpty || Arabic.same($0.country, country) }.map(\.city))
        return VStack(alignment: .leading, spacing: 12) {
            InputBox(hint: "ابحث بالاسم أو المدينة أو الحلقة...", text: $q)
            HStack(spacing: 12) {
                Menu {
                    Button("كل الدول") { country = ""; city = "" }
                    ForEach(countries, id: \.self) { c in Button(c) { country = c; city = "" } }
                } label: { SelectBox(text: country.isEmpty ? "كل الدول" : country, wide: true) }
                Menu {
                    Button("كل المدن") { city = "" }
                    ForEach(cities, id: \.self) { c in Button(c) { city = c } }
                } label: { SelectBox(text: city.isEmpty ? "كل المدن" : city, wide: true) }
            }
            Flow(spacing: 8, lineSpacing: 8) {
                Menu {
                    ForEach(Self.sorts, id: \.0) { s in Button(s.1) { sort = s.0 } }
                } label: { SelectBox(text: Self.sorts.first { $0.0 == sort }?.1 ?? "بالحروف", options: Self.sorts.map { $0.1 }) }
                TextToggle(label: "● المتّصلون الآن", on: onlyOnline, onBg: Color(hex: 0xD1FAE5), onFg: Color(hex: 0x047857)) { onlyOnline.toggle() }
                TextToggle(label: "★ المشرفون فقط", on: onlyAdmins, onBg: p.gold500.opacity(0.15), onFg: p.gold600) { onlyAdmins.toggle() }
                TextToggle(label: more ? "تصفيةٌ أقلّ" : "تصفيةٌ أوسع") { more.toggle() }
                if anyFilter {
                    TextToggle(label: "مسحُ التصفية", on: true, onBg: .clear, onFg: p.errFg) { clearAll() }
                }
                if isAdmin {
                    TextToggle(label: "دليل المشرفين") { shell.goWeb("/members") }
                }
            }
            if more {
                Rectangle().fill(p.b50).frame(height: 1)
                VStack(spacing: 10) {
                    Menu {
                        Button("كلّ التخصّصات") { specialty = "" }
                        ForEach(Arabic.unique(all.map(\.specialty)), id: \.self) { c in Button(c) { specialty = c } }
                    } label: { SelectBox(text: specialty.isEmpty ? "كلّ التخصّصات" : specialty, wide: true) }
                    Menu {
                        Button("كلّ المهن") { occupation = "" }
                        ForEach(Arabic.unique(all.map(\.occupation)), id: \.self) { c in Button(c) { occupation = c } }
                    } label: { SelectBox(text: occupation.isEmpty ? "كلّ المهن" : occupation, wide: true) }
                    Menu {
                        Button("كلّ الجنسيّات") { nationality = "" }
                        ForEach(Arabic.unique(all.flatMap { $0.nationality.components(separatedBy: "، ") }), id: \.self) { c in
                            Button(c) { nationality = c }
                        }
                    } label: { SelectBox(text: nationality.isEmpty ? "كلّ الجنسيّات" : nationality, wide: true) }
                    Menu {
                        ForEach(Self.seens, id: \.0) { s in Button(s.1) { seen = s.0 } }
                    } label: { SelectBox(text: Self.seens.first { $0.0 == seen }?.1 ?? "آخرُ ظهور: الكلّ", wide: true) }
                    Menu {
                        ForEach(Self.hifzes, id: \.0) { s in Button(s.1) { minHifz = s.0 } }
                    } label: { SelectBox(text: Self.hifzes.first { $0.0 == minHifz }?.1 ?? "الحفظ: الكلّ", wide: true) }
                }
            }
        }
        .padding(16)
        .card()
    }

    private func filtered(_ all: [MemberRow]) -> [MemberRow] {
        let needle = q.trimmingCharacters(in: .whitespaces)
        var list = all.filter { m in
            if !country.isEmpty && !Arabic.same(m.country, country) { return false }
            if !city.isEmpty && !Arabic.same(m.city, city) { return false }
            if !specialty.isEmpty && !Arabic.same(m.specialty, specialty) { return false }
            if !occupation.isEmpty && !Arabic.same(m.occupation, occupation) { return false }
            if !nationality.isEmpty && !Arabic.contains(m.nationality, nationality) { return false }
            if minHifz > 0 && m.hifz < minHifz { return false }
            if onlyOnline && !m.online { return false }
            if onlyAdmins && !m.isAdmin && !m.roomsOfficer { return false }
            if seen != 0 {
                let d = m.daysAway
                if seen > 0 && !(d < 0 || d >= seen) { return false }
                if seen < 0 && (d < 0 || d > -seen) { return false }
            }
            if !needle.isEmpty && !Arabic.contains(m.haystack, needle) { return false }
            return true
        }
        let byName: (MemberRow, MemberRow) -> Bool = { Arabic.normalize($0.name) < Arabic.normalize($1.name) }
        switch sort {
        case "new":
            list.sort { ($0.joinedAt ?? .distantPast) > ($1.joinedAt ?? .distantPast) }
        case "seen", "away":
            func at(_ m: MemberRow) -> Double {
                if m.online { return .infinity }
                return m.lastSeen?.timeIntervalSince1970 ?? -.infinity
            }
            list.sort { a, b in
                let x = at(a), y = at(b)
                if x == y { return byName(a, b) }
                return sort == "seen" ? x > y : x < y
            }
        case "online":
            list.sort { a, b in a.online != b.online ? a.online : byName(a, b) }
        default:
            list.sort(by: byName)
        }
        return list
    }

    /// بطاقةُ العضو — كـ`MemberCard` في الموقع: صورتُه، واسمُه ولقبُه، وعملُه، وآخرُ ظهوره.
    private func card(_ m: MemberRow) -> some View {
        Button { shell.go("/members/\(m.id)") } label: {
            HStack(spacing: 12) {
                ZStack(alignment: .bottomLeading) {
                    Avatar(url: m.avatar, size: 42)
                    if m.online {
                        Circle().fill(Color(hex: 0x10B981))
                            .frame(width: 11, height: 11)
                            .overlay(Circle().stroke(p.surface, lineWidth: 2))
                    }
                }
                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: 6) {
                        Text(m.name.isEmpty ? "عضو" : m.name)
                            .font(.app(size: 14, weight: .bold)).foregroundColor(p.b800).lineLimit(1)
                        if !m.badge.isEmpty {
                            Text(m.badge).font(.app(size: 10, weight: .semibold)).foregroundColor(p.gold600)
                                .padding(.horizontal, 6).padding(.vertical, 1)
                                .background(Capsule().fill(p.gold500.opacity(0.15)))
                                .lineLimit(1)
                        }
                    }
                    Text(m.occupation.isEmpty ? "—" : m.occupation)
                        .font(.app(size: 11.5)).foregroundColor(p.b500).lineLimit(1)
                    Text(m.online ? "حاضرٌ الآن" : m.lastSeen.map { "آخر ظهور " + Clock.ago($0) } ?? "لم يدخل بعد")
                        .font(.app(size: 10.5, weight: m.online ? .semibold : .regular))
                        .foregroundColor(m.online ? Color(hex: 0x059669) : p.b400)
                        .lineLimit(1)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .padding(12)
            .card()
        }
        .buttonStyle(Pressable())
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
