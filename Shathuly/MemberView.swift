import SwiftUI

// MARK: - النموذج (`/api/app/v1/members/<id>`) — كـ`MemberScreen.kt`

struct MemberLink: Identifiable, Hashable {
    let label: String
    let url: String
    var id: String { url }
}

struct MemberProfile {
    let id: String
    let name: String
    let avatar: String
    let country: String
    let city: String
    let nationality: String
    let occupation: String
    let occupationDetails: String
    let marital: String
    let khalwa: Bool
    let age: Int
    let studyLevel: String
    let studyMajor: String
    let specialty: String
    let hifz: String
    let joinedYear: Int
    let ijazat: String
    let ijazaFiles: [String]
    let books: String
    let bio: String
    let links: [MemberLink]
    let waURL: String
    let isAdmin: Bool
    let roomsOfficer: Bool
    let title: String
    let online: Bool
    let createdAt: Date?
    /* للمشرف وحدَه — وخاليةٌ لغيره */
    let email: String
    let phone: String
    let waPhone: String
    let waEnabled: Bool
    let waTime: String
    let pushAwrad: Bool
    let pushTime: String
    let timezone: String
    let birthDate: String
    let lastSeen: Date?
    let approvedBy: String

    var place: String { [city, country].filter { !$0.isEmpty }.joined(separator: "، ") }

    static func parse(_ m: JSON) -> MemberProfile {
        MemberProfile(
            id: m.str("id"), name: m.str("full_name"), avatar: m.str("avatar_url"),
            country: m.str("country"), city: m.str("city"), nationality: m.str("nationality"),
            occupation: m.str("occupation"), occupationDetails: m.str("occupation_details"),
            marital: m.str("marital_status"), khalwa: m.bool("khalwa"), age: m.int("age"),
            studyLevel: m.str("study_level"), studyMajor: m.str("study_major"),
            specialty: m.str("specialty"), hifz: m.str("hifz_label"),
            joinedYear: m.int("joined_year"), ijazat: m.str("ijazat"),
            ijazaFiles: m.strings("ijaza_files"), books: m.str("books_studied"), bio: m.str("bio"),
            links: m.arr("links").compactMap { l in
                let u = l.str("url")
                return u.isEmpty ? nil : MemberLink(label: l.str("label"), url: u)
            },
            waURL: m.str("wa_url"), isAdmin: m.bool("is_admin"), roomsOfficer: m.bool("rooms_officer"),
            title: m.str("title"), online: m.bool("online"), createdAt: Clock.parse(m.str("created_at")),
            email: m.str("email"), phone: m.str("phone"), waPhone: m.str("wa_phone"),
            waEnabled: m.bool("wa_enabled"), waTime: m.str("wa_time"), pushAwrad: m.bool("push_awrad"),
            pushTime: m.str("push_time"), timezone: m.str("timezone"), birthDate: m.str("birth_date"),
            lastSeen: Clock.parse(m.str("last_seen")), approvedBy: m.str("approved_by")
        )
    }
}

// MARK: - الشاشة

/// صفحةُ العضو أصليّةً: صورتُه وبياناتُه، ومراسلتُه وواتسابُه، والتزامُه بالأوراد
/// (صفحةُ الموقع)، وحظرُه (2.118). وبياناتُ الإشراف للمشرف وحدَه.
struct MemberView: View {
    @EnvironmentObject private var shell: Shell
    @EnvironmentObject private var repo: Repo
    @Environment(\.palette) private var p
    @Environment(\.openURL) private var openURL
    let memberId: String

    @State private var m: MemberProfile?
    @State private var sheikh = "الشيخ"
    @State private var isMe = false
    @State private var canCommitment = false
    @State private var error = ""
    @State private var busy = ""
    @State private var blocked = false
    @State private var askBlock = false
    @State private var note = ""
    @State private var shown: Shown?

    private var viewerIsAdmin: Bool { shell.isAdmin || repo.snap?.isAdmin == true }

    var body: some View {
        SubPage(title: "", refresh: { await load() }) {
            if let m {
                head(m)
                FormNote(text: note, ok: note.hasPrefix("أُلغي") || note.hasPrefix("حُظر"))
                details(m)
                if viewerIsAdmin { adminPart(m) }
                if !isMe && !m.isAdmin { blockPart(m) }
            } else if !error.isEmpty {
                EmptyCard(text: error)
            } else {
                EmptyCard(text: "جارٍ الجلب…")
            }
        }
        .task(id: memberId) { await load() }
        .sheet(item: $shown) { s in ImageViewer(url: s.url) }
        .confirmationDialog("حظر \(m?.name ?? "هذا العضو")؟", isPresented: $askBlock, titleVisibility: .visible) {
            Button("حظر", role: .destructive) { Task { await setBlocked(true) } }
            Button("إلغاء", role: .cancel) {}
        } message: {
            Text("لا ترى رسائله في الغرف، ولا يراسلك ولا تراسله. وتُلغيه متى شئت.")
        }
    }

    // MARK: الأجزاء — على صورة صفحة العضو في الموقع

    private func head(_ m: MemberProfile) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 14) {
                ZStack(alignment: .bottomLeading) {
                    Button {
                        if let u = absURL(m.avatar) { shown = Shown(url: u) }
                    } label: { Avatar(url: m.avatar, size: 72) }
                    .accessibilityLabel("صورة \(m.name) — اضغط لتكبيرها")
                    .buttonStyle(Pressable())
                    if m.online {
                        Circle().fill(Color(hex: 0x10B981))
                            .frame(width: 14, height: 14)
                            .overlay(Circle().stroke(p.surface, lineWidth: 2))
                    }
                }
                VStack(alignment: .leading, spacing: 4) {
                    HStack(spacing: 6) {
                        Text(m.name.isEmpty ? "عضو" : m.name)
                            .font(.display(size: 18, weight: .bold)).foregroundColor(p.b800)
                        let badge = !m.title.isEmpty ? m.title : m.isAdmin ? "مشرف" : m.roomsOfficer ? "مسؤول المذاكرات" : ""
                        if !badge.isEmpty { GoldChip(text: badge) }
                    }
                    if !m.place.isEmpty {
                        Text(m.place).font(.app(size: 12)).foregroundColor(p.b500)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            if !m.bio.isEmpty {
                Text(m.bio).font(.app(size: 13.5)).foregroundColor(p.b700)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(12)
                    .background(RoundedRectangle(cornerRadius: 14).fill(p.b50))
            }
            /* كالموقع: الروابطُ أوّلاً، ثمّ «مراسلة العضو» و«التزامه بالأوراد»، ثمّ زرُّ الواتساب */
            if !m.links.isEmpty {
                Flow(spacing: 8, lineSpacing: 8) {
                    ForEach(m.links) { l in
                        Button { if let u = URL(string: l.url) { openURL(u) } } label: {
                            Text(l.label)
                                .font(.app(size: 12, weight: .semibold)).foregroundColor(p.b700)
                                .padding(.horizontal, 12).padding(.vertical, 8)
                                .background(RoundedRectangle(cornerRadius: 12).fill(p.b50))
                        }
                        .buttonStyle(Pressable())
                    }
                }
            }
            if !isMe {
                if !blocked {
                    WideButton(label: busy == "dm" ? "..." : "مراسلة العضو", busy: busy == "dm") { Task { await openChat(m) } }
                }
                if canCommitment {
                    WideButton(label: "التزامه بالأوراد", secondary: true) {
                        shell.go("/commitment?user=\(m.id)")
                    }
                }
                if !m.waURL.isEmpty, let u = URL(string: m.waURL) {
                    Button { openURL(u) } label: {
                        HStack(spacing: 6) {
                            Image(systemName: "phone.bubble.left.fill").font(.app(size: 14))
                            Text("محادثة واتساب").font(.app(size: 14, weight: .semibold))
                        }
                        .foregroundColor(Color(hex: 0x128C7E))
                        .padding(.horizontal, 16).padding(.vertical, 10)
                        .background(RoundedRectangle(cornerRadius: 12).fill(Color(hex: 0x25D366, alpha: 0.12)))
                    }
                    .buttonStyle(Pressable())
                }
            }
        }
        .padding(18)
        .card()
    }

    /// سطرُ «اسمٌ … قيمة» في جدول البيانات — والخالي «—» كالموقع.
    private func tableRow(_ label: String, _ value: String) -> some View {
        /* كالموقع: الاسمُ في عمودٍ ثابتٍ (١٢٨) والقيمةُ بعده مباشرةً — لا في الطرف الآخر */
        HStack(alignment: .top, spacing: 16) {
            Text(label).font(.app(size: 12, weight: .semibold)).foregroundColor(p.b500)
                .frame(width: 128, alignment: .leading)
            Text(value.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? "—" : value)
                .font(.app(size: 14)).foregroundColor(p.b800)
                .fixedSize(horizontal: false, vertical: true)
                .textSelection(.enabled)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
    }

    private func table(_ rows: [(String, String)]) -> some View {
        VStack(spacing: 0) {
            ForEach(Array(rows.enumerated()), id: \.offset) { i, r in
                if i > 0 { Rectangle().fill(p.b50).frame(height: 1) }
                tableRow(r.0, r.1)
            }
        }
    }

    private func details(_ m: MemberProfile) -> some View {
        var rows: [(String, String)] = [
            ("العمر", m.age > 0 ? "\(m.age)" : ""),
            ("الجنسية", m.nationality),
            ("الحالة الاجتماعية", m.marital),
            ("العمل", m.occupation),
        ]
        if !m.occupationDetails.isEmpty { rows.append(("تفاصيل العمل", m.occupationDetails)) }
        rows += [
            ("الدولة", m.country),
            ("المدينة", m.city),
            ("دخول الخلوة", m.khalwa ? "نعم" : "لا"),
            ("الدرجة العلمية", m.studyLevel),
            ("التخصص الدراسي", m.studyMajor),
            ("التخصص في العلوم الشرعية", m.specialty),
            ("الحفظ", m.hifz.isEmpty ? "لم يتم التحديد" : m.hifz),
            ("سنة بداية السلوك", m.joinedYear > 0 ? "\(m.joinedYear)" : ""),
            ("الإجازات", m.ijazat),
        ]
        if !m.books.isEmpty { rows.append(("الكتب التي درسها على \(sheikh)", m.books)) }
        return VStack(alignment: .leading, spacing: 0) {
            table(rows)
            if !m.ijazaFiles.isEmpty {
                Rectangle().fill(p.b50).frame(height: 1)
                VStack(alignment: .leading, spacing: 6) {
                    Text("وثائق الإجازات").font(.app(size: 12.5, weight: .bold)).foregroundColor(p.b700)
                    ForEach(Array(m.ijazaFiles.enumerated()), id: \.offset) { i, f in
                        let pdf = f.lowercased().hasSuffix(".pdf")
                        Button {
                            guard let u = absURL(f) else { return }
                            if pdf { openURL(u) } else { shown = Shown(url: u) }
                        } label: {
                            Text((pdf ? "📄 ملف PDF" : "🖼️ صورة إجازة") + " \(i + 1)")
                                .font(.app(size: 13, weight: .semibold)).foregroundColor(p.b600)
                        }
                    }
                }
                .padding(.horizontal, 16).padding(.vertical, 12)
            }
        }
        .padding(4)
        .card()
    }

    private func adminPart(_ m: MemberProfile) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            Text("بيانات خاصة بالإشراف").font(.display(size: 14, weight: .bold)).foregroundColor(p.gold600)
                .padding(.horizontal, 16).padding(.top, 16).padding(.bottom, 4)
            table([
                ("البريد الإلكتروني", m.email),
                ("الهاتف", m.phone),
                ("رقم الواتساب", m.waPhone),
                ("تاريخ الميلاد", m.birthDate.isEmpty ? "" : Clock.pretty(m.birthDate)),
                ("المنطقة الزمنية", m.timezone),
                ("تذكير الموقع", m.pushAwrad ? "مفعّل — \(m.pushTime)" : "مطفأ"),
                ("تذكير الواتساب", m.waEnabled ? "مفعّل — \(m.waTime)" : "مطفأ"),
                ("تاريخ الانضمام", m.createdAt.map { Clock.pretty(String(Clock.stamp($0).prefix(10))) } ?? ""),
                ("قَبِل طلبَ انضمامه", m.approvedBy),
            ])
        }
        .padding(4)
        .card()
    }

    private func blockPart(_ m: MemberProfile) -> some View {
        Button {
            if blocked { Task { await setBlocked(false) } } else { askBlock = true }
        } label: {
            Text(blocked ? "إلغاء حظر هذا العضو" : "حظر هذا العضو")
                .font(.app(size: 13, weight: .semibold))
                .foregroundColor(blocked ? p.b600 : p.errFg)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 8)
        }
        .disabled(busy == "block")
    }

    // MARK: النداءات

    private func load() async {
        if Demo.on {
            m = Demo.member()
            return
        }
        do {
            let o = try await Net.get("/api/app/v1/members/\(memberId)")
            if let mm = o.obj("member") { m = MemberProfile.parse(mm) }
            let t = o.str("sheikh_title")
            if !t.isEmpty { sheikh = t }
            isMe = o.bool("is_me")
            canCommitment = o.bool("can_commitment")
            error = ""
            if !isMe {
                let b = try? await Net.get("/api/me/blocks")
                blocked = b?.arr("rows").contains { $0.str("id") == memberId } ?? false
            }
        } catch {
            if m == nil { self.error = Net.message(error) }
        }
    }

    private func openChat(_ m: MemberProfile) async {
        busy = "dm"
        defer { busy = "" }
        do {
            let o = try await Net.send("POST", "/api/chat/dm", ["user_id": m.id])
            let id = o.str("id")
            if !id.isEmpty { shell.go("/chat/\(id)") }
        } catch {
            note = Net.message(error)
        }
    }

    private func setBlocked(_ on: Bool) async {
        busy = "block"
        defer { busy = "" }
        do {
            if on {
                _ = try await Net.send("POST", "/api/me/blocks", ["user_id": memberId])
                note = "حُظر هذا العضو — لا ترى رسائله ولا يراسلك."
            } else {
                _ = try await Net.send("DELETE", "/api/me/blocks?user_id=\(memberId)")
                note = "أُلغي الحظر."
            }
            blocked = on
        } catch {
            note = Net.message(error)
        }
    }
}
