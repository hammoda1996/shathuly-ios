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
        SubPage(title: m?.name.isEmpty == false ? m!.name : "عضو", refresh: { await load() }) {
            if let m {
                head(m)
                actions(m)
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

    // MARK: الأجزاء

    private func head(_ m: MemberProfile) -> some View {
        VStack(spacing: 10) {
            ZStack(alignment: .bottomLeading) {
                Button {
                    if let u = absURL(m.avatar) { shown = Shown(url: u) }
                } label: { Avatar(url: m.avatar, size: 96) }
                .buttonStyle(Pressable())
                if m.online {
                    Circle().fill(Color(hex: 0x10B981))
                        .frame(width: 18, height: 18)
                        .overlay(Circle().stroke(p.surface, lineWidth: 3))
                }
            }
            Text(m.name.isEmpty ? "عضو" : m.name)
                .font(.system(size: 20, weight: .bold)).foregroundColor(p.b800)
                .multilineTextAlignment(.center)
            let badge = !m.title.isEmpty ? m.title : m.isAdmin ? "مشرف" : m.roomsOfficer ? "مسؤول المذاكرات" : ""
            if !badge.isEmpty { GoldChip(text: badge) }
            let sub = [m.occupation, m.place].filter { !$0.isEmpty }.joined(separator: " · ")
            if !sub.isEmpty {
                Text(sub).font(.system(size: 13)).foregroundColor(p.b500).multilineTextAlignment(.center)
            }
            if m.online {
                Text("متّصل الآن").font(.system(size: 12, weight: .semibold)).foregroundColor(Color(hex: 0x10B981))
            }
            if !m.bio.isEmpty {
                Text(m.bio).font(.system(size: 14)).foregroundColor(p.b700)
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.top, 2)
            }
        }
        .frame(maxWidth: .infinity)
        .padding(18)
        .card()
    }

    @ViewBuilder
    private func actions(_ m: MemberProfile) -> some View {
        if !isMe {
            VStack(spacing: 8) {
                if !blocked {
                    WideButton(label: "مراسلة العضو", busy: busy == "dm") { Task { await openChat(m) } }
                }
                if !m.waURL.isEmpty, let u = URL(string: m.waURL) {
                    WideButton(label: "محادثة واتساب", secondary: true) { openURL(u) }
                }
                if canCommitment {
                    WideButton(label: "التزامه بالأوراد", secondary: true) {
                        shell.goWeb("/commitment?user=\(m.id)")
                    }
                }
            }
        }
        if !m.links.isEmpty {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 6) {
                    ForEach(m.links) { l in
                        Button { if let u = URL(string: l.url) { openURL(u) } } label: {
                            FilterChip(label: l.label, on: false, icon: "arrow.up.left")
                        }
                    }
                }
            }
        }
    }

    private func details(_ m: MemberProfile) -> some View {
        VStack(spacing: 12) {
            Panel(title: "البيانات") {
                InfoRow(label: "العمر", value: m.age > 0 ? "\(m.age) سنة" : "")
                InfoRow(label: "الجنسية", value: m.nationality)
                InfoRow(label: "الحالة الاجتماعية", value: m.marital)
                InfoRow(label: "العمل", value: m.occupation)
                InfoRow(label: "تفاصيل العمل", value: m.occupationDetails)
                InfoRow(label: "الدولة", value: m.country)
                InfoRow(label: "المدينة", value: m.city)
                InfoRow(label: "دخول الخلوة", value: m.khalwa ? "نعم" : "لا")
                InfoRow(label: "تاريخ الانضمام", value: m.createdAt.map { Clock.pretty(String(Clock.stamp($0).prefix(10))) } ?? "")
            }
            let study = [m.studyLevel, m.studyMajor, m.specialty, m.hifz, m.ijazat, m.books].contains { !$0.isEmpty }
            if study || m.joinedYear > 0 || !m.ijazaFiles.isEmpty {
                Panel(title: "العلم والسلوك") {
                    InfoRow(label: "الدرجة العلمية", value: m.studyLevel)
                    InfoRow(label: "التخصص الدراسي", value: m.studyMajor)
                    InfoRow(label: "التخصص في العلوم الشرعية", value: m.specialty)
                    InfoRow(label: "الحفظ", value: m.hifz)
                    InfoRow(label: "سنة بداية السلوك", value: m.joinedYear > 0 ? "\(m.joinedYear)" : "")
                    InfoRow(label: "الإجازات", value: m.ijazat)
                    InfoRow(label: "الكتب التي درسها على \(sheikh)", value: m.books)
                    if !m.ijazaFiles.isEmpty {
                        Text("وثائق الإجازات").font(.system(size: 11.5)).foregroundColor(p.b500)
                        ForEach(Array(m.ijazaFiles.enumerated()), id: \.offset) { i, f in
                            let pdf = f.lowercased().hasSuffix(".pdf")
                            Button {
                                guard let u = absURL(f) else { return }
                                if pdf { openURL(u) } else { shown = Shown(url: u) }
                            } label: {
                                Text((pdf ? "📄 ملف PDF" : "🖼️ صورة إجازة") + " \(i + 1)")
                                    .font(.system(size: 13, weight: .semibold)).foregroundColor(p.b600)
                            }
                        }
                    }
                }
            }
        }
    }

    private func adminPart(_ m: MemberProfile) -> some View {
        Panel(title: "بيانات خاصة بالإشراف") {
            InfoRow(label: "البريد الإلكتروني", value: m.email)
            InfoRow(label: "الهاتف", value: m.phone)
            InfoRow(label: "رقم الواتساب", value: m.waPhone)
            InfoRow(label: "تاريخ الميلاد", value: m.birthDate)
            InfoRow(label: "المنطقة الزمنية", value: m.timezone)
            InfoRow(label: "تذكير الموقع", value: m.pushAwrad ? "مفعّل — \(m.pushTime)" : "مطفأ")
            InfoRow(label: "تذكير الواتساب", value: m.waEnabled ? "مفعّل — \(m.waTime)" : "مطفأ")
            InfoRow(label: "آخر ظهور", value: m.lastSeen.map { Clock.ago($0) } ?? "")
            InfoRow(label: "قَبِل طلبَ انضمامه", value: m.approvedBy)
        }
    }

    private func blockPart(_ m: MemberProfile) -> some View {
        Button {
            if blocked { Task { await setBlocked(false) } } else { askBlock = true }
        } label: {
            Text(blocked ? "إلغاء حظر هذا العضو" : "حظر هذا العضو")
                .font(.system(size: 13, weight: .semibold))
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
