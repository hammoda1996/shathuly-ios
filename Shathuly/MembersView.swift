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

    var place: String { [city, country].filter { !$0.isEmpty }.joined(separator: "، ") }

    /// ما يُبحث فيه.
    var haystack: String { [name, city, country, occupation, specialty, nationality, title].joined(separator: " ") }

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
                lastSeen: Clock.parse(m.str("last_seen"))
            )
        }
    }
}

/// توحيدُ الكتابة العربيّة للبحث والمقارنة — كـ`Arabic.kt` (الهمزات والياء والتاء المربوطة والتشكيل).
enum Arabic {
    static func normalize(_ s: String) -> String {
        var out = ""
        for ch in s.lowercased() {
            switch ch {
            case "ی", "ۍ", "ې", "ى": out.append("ي")
            case "ک", "ڪ": out.append("ك")
            case "ھ", "ہ", "ﻩ": out.append("ه")
            case "آ", "أ", "إ", "ٱ", "ٲ", "ٳ": out.append("ا")
            case "ة": out.append("ه")
            case "ؤ": out.append("و")
            case "ئ": out.append("ي")
            case "\u{0640}": continue
            default:
                if let v = ch.unicodeScalars.first?.value, (0x064B...0x065F).contains(v) || v == 0x0670 { continue }
                out.append(ch)
            }
        }
        return out.trimmingCharacters(in: .whitespaces)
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

/// الأعضاءُ أصليّةً — كـ`MembersScreen.kt`: بحثٌ، وتصفيةٌ بالدولة والمدينة، والمتّصلون، والمشرفون،
/// وترتيبٌ بالاسم أو الأحدث أو المتّصلين. وصفحةُ العضو صفحةُ الموقع.
struct MembersView: View {
    @EnvironmentObject private var repo: Repo
    @EnvironmentObject private var shell: Shell
    @Environment(\.palette) private var p
    @State private var q = ""
    @State private var country = ""
    @State private var city = ""
    @State private var onlyOnline = false
    @State private var onlyAdmins = false
    @State private var sort = "name"

    var body: some View {
        let all = repo.members ?? []
        let list = filtered(all)
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 8) {
                HStack {
                    Text("الأعضاء").font(.system(size: 21, weight: .bold)).foregroundColor(p.b800)
                    Spacer()
                    if !all.isEmpty {
                        Text("\(list.count) من \(all.count)").font(.system(size: 12)).foregroundColor(p.b500)
                    }
                }
                search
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
        .background(p.bg.ignoresSafeArea())
        .refreshable { await repo.refreshMembers() }
        .task { await repo.refreshMembersIfStale() }
    }

    private var search: some View {
        HStack(spacing: 8) {
            Image(systemName: "magnifyingglass").foregroundColor(p.b400)
            TextField("ابحث باسمٍ أو مدينةٍ أو عمل", text: $q)
                .font(.system(size: 14))
                .submitLabel(.search)
            if !q.isEmpty {
                Button { q = "" } label: { Image(systemName: "xmark.circle.fill").foregroundColor(p.b300) }
            }
        }
        .padding(.horizontal, 12).padding(.vertical, 10)
        .background(RoundedRectangle(cornerRadius: 14).fill(p.surface))
        .overlay(RoundedRectangle(cornerRadius: 14).stroke(p.b100, lineWidth: 1))
    }

    private func filters(_ all: [MemberRow]) -> some View {
        let countries = Arabic.unique(all.map(\.country))
        let cities = Arabic.unique(all.filter { country.isEmpty || Arabic.same($0.country, country) }.map(\.city))
        return ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 6) {
                Menu {
                    Button("كلّ الدول") { country = ""; city = "" }
                    ForEach(countries, id: \.self) { c in Button(c) { country = c; city = "" } }
                } label: { FilterChip(label: country.isEmpty ? "الدولة" : country, on: !country.isEmpty) }
                Menu {
                    Button("كلّ المدن") { city = "" }
                    ForEach(cities, id: \.self) { c in Button(c) { city = c } }
                } label: { FilterChip(label: city.isEmpty ? "المدينة" : city, on: !city.isEmpty) }
                Button { onlyOnline.toggle() } label: { FilterChip(label: "المتّصلون", on: onlyOnline, icon: onlyOnline ? "checkmark" : "") }
                Button { onlyAdmins.toggle() } label: { FilterChip(label: "المشرفون", on: onlyAdmins, icon: onlyAdmins ? "checkmark" : "") }
                Menu {
                    Button("بالاسم") { sort = "name" }
                    Button("الأحدث انضماماً") { sort = "new" }
                    Button("المتّصلون أوّلاً") { sort = "online" }
                } label: {
                    FilterChip(label: sort == "new" ? "الأحدث" : sort == "online" ? "المتّصلون أوّلاً" : "بالاسم", on: false, icon: "arrow.up.arrow.down")
                }
                if !country.isEmpty || !city.isEmpty || onlyOnline || onlyAdmins || !q.isEmpty {
                    Button("مسحُ التصفية") {
                        q = ""; country = ""; city = ""; onlyOnline = false; onlyAdmins = false
                    }
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundColor(p.errFg)
                    .padding(.horizontal, 6)
                }
            }
        }
    }

    private func filtered(_ all: [MemberRow]) -> [MemberRow] {
        var list = all
        if !country.isEmpty { list = list.filter { Arabic.same($0.country, country) } }
        if !city.isEmpty { list = list.filter { Arabic.same($0.city, city) } }
        if onlyOnline { list = list.filter(\.online) }
        if onlyAdmins { list = list.filter { $0.isAdmin || $0.roomsOfficer } }
        let needle = q.trimmingCharacters(in: .whitespaces)
        if !needle.isEmpty { list = list.filter { Arabic.contains($0.haystack, needle) } }
        switch sort {
        case "new":
            list.sort { ($0.joinedAt ?? .distantPast) > ($1.joinedAt ?? .distantPast) }
        case "online":
            list.sort { a, b in
                if a.online != b.online { return a.online }
                return Arabic.normalize(a.name) < Arabic.normalize(b.name)
            }
        default:
            list.sort { Arabic.normalize($0.name) < Arabic.normalize($1.name) }
        }
        return list
    }

    private func card(_ m: MemberRow) -> some View {
        Button { shell.go("/members/\(m.id)") } label: {
            HStack(spacing: 12) {
                ZStack(alignment: .bottomLeading) {
                    Avatar(url: m.avatar, size: 46)
                    if m.online {
                        Circle().fill(Color(hex: 0x10B981))
                            .frame(width: 11, height: 11)
                            .overlay(Circle().stroke(p.surface, lineWidth: 2))
                    }
                }
                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: 6) {
                        Text(m.name.isEmpty ? "عضو" : m.name)
                            .font(.system(size: 14, weight: .bold)).foregroundColor(p.b800).lineLimit(1)
                        let badge = !m.title.isEmpty ? m.title : m.isAdmin ? "مشرف" : m.roomsOfficer ? "مسؤول المذاكرات" : ""
                        if !badge.isEmpty { GoldChip(text: badge).lineLimit(1) }
                    }
                    Text([m.occupation, m.place].filter { !$0.isEmpty }.joined(separator: " · ").isEmpty ? "—" : [m.occupation, m.place].filter { !$0.isEmpty }.joined(separator: " · "))
                        .font(.system(size: 11.5)).foregroundColor(p.b500).lineLimit(1)
                    if m.online {
                        Text("متّصل الآن").font(.system(size: 10.5)).foregroundColor(Color(hex: 0x10B981))
                    } else if let seen = m.lastSeen {
                        Text("آخر ظهور " + Clock.ago(seen)).font(.system(size: 10.5)).foregroundColor(p.b400)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                Image(systemName: "chevron.left").font(.system(size: 13, weight: .semibold)).foregroundColor(p.b300)
            }
            .padding(.horizontal, 14).padding(.vertical, 12)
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
            Text(label).font(.system(size: 12, weight: .semibold)).lineLimit(1)
            if !icon.isEmpty { Image(systemName: icon).font(.system(size: 9, weight: .bold)) }
        }
        .foregroundColor(on ? .white : p.b700)
        .padding(.horizontal, 12).padding(.vertical, 7)
        .background(Capsule().fill(on ? p.primary : p.surface))
        .overlay(Capsule().stroke(on ? .clear : p.b100, lineWidth: 1))
    }
}
