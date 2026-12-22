import PhotosUI
import SwiftUI
import UniformTypeIdentifiers

/// قوائمُ الاختيار (`/api/app/v1/lists`) — الدولُ ومدنُها والجنسيّاتُ والمهنُ وأخواتُها.
struct PickLists {
    var countries: [String] = []
    var cities: [String: [String]] = [:]
    var nationalities: [String] = []
    var sep = "، "
    var maxNationalities = 4
    var degrees: [String] = []
    var majors: [String] = []
    var specialties: [String] = []
    var occupations: [String] = []
    var marital: [String] = []
    var hifz: [HifzOpt] = []
    var sheikh = "الشيخ"

    static func parse(_ o: JSON) -> PickLists {
        var l = PickLists()
        l.countries = o.strings("countries")
        if let c = o["cities"] as? [String: Any] {
            for (k, v) in c { l.cities[k] = (v as? [Any])?.compactMap { $0 as? String } ?? [] }
        }
        l.nationalities = o.strings("nationalities")
        if !o.str("nationality_sep").isEmpty { l.sep = o.str("nationality_sep") }
        l.maxNationalities = o.int("nationality_max", 4)
        l.degrees = o.strings("degrees")
        l.majors = o.strings("study_majors")
        l.specialties = o.strings("specialties")
        l.occupations = o.strings("occupations")
        l.marital = o.strings("marital_statuses")
        l.hifz = o.arr("hifz").map { HifzOpt(juz: $0.int("juz"), label: $0.str("label")) }
        if !o.str("sheikh_title").isEmpty { l.sheikh = o.str("sheikh_title") }
        return l
    }
}

/// «حسابي» أصليّاً — كـ`ProfileScreen.kt`: الصورةُ والبياناتُ كلُّها، والإجازات،
/// والدخولُ بجوجل، والمحظورون، والبريدُ وكلمةُ المرور، والخصوصيّة، والخروجُ وحذفُ الحساب.
///
/// والملفُّ يُقرأ كلُّه من `/api/me` ويُردّ كلُّه وقد عُدّل فيه — كما يصنع الموقع —
/// فلا يُمحى منه حقلٌ لا تعرضه الشاشة.
struct ProfileView: View {
    @EnvironmentObject private var shell: Shell
    @EnvironmentObject private var repo: Repo
    @Environment(\.palette) private var p
    @Environment(\.openURL) private var openURL

    @State private var user: JSON = [:]
    @State private var loaded = false
    @State private var error = ""
    @State private var lists = PickLists()
    @State private var busy = ""
    @State private var note = ""
    @State private var noteOk = false

    @State private var avatarPick: PhotosPickerItem?
    @State private var ijazaPick: PhotosPickerItem?
    @State private var pdfImport = false
    @State private var ijazaNote = ""

    @State private var google = false
    @State private var googleClient = ""
    @State private var blocked: [BlockedRow] = []
    @State private var cropping: Croppable?

    @State private var showEmail = false
    @State private var newEmail = ""
    @State private var emailPw = ""
    @State private var emailNote = ""
    @State private var showPw = false
    @State private var pwNow = ""
    @State private var pwNew = ""
    @State private var pwAgain = ""
    @State private var pwNote = ""

    @State private var askSignOut = false
    @State private var askDelete = false
    @State private var askDelete2 = false

    var body: some View {
        SubPage(
            title: "حسابي",
            trailing: user.str("role") == "admin"
                ? AnyView(Text("مشرف").font(.app(size: 11, weight: .semibold)).foregroundColor(p.b600)
                    .padding(.horizontal, 10).padding(.vertical, 4).background(Capsule().fill(p.sand100)))
                : nil,
            refresh: { await load() }
        ) {
            if !loaded {
                EmptyCard(text: error.isEmpty ? "جارٍ الجلب…" : error)
            } else {
                Group {
                    head
                    emailCard
                    googleCard
                    blockedCard
                    passwordCard
                    notifyLink
                    fontCard
                }
                Group {
                    missingCard
                    basics
                    place
                    study
                    socials
                }
                Group {
                    FormNote(text: note, ok: noteOk)
                    WideButton(label: busy == "save" ? "جارٍ الحفظ..." : "حفظ البيانات", busy: busy == "save") {
                        Task { await save() }
                    }
                    WideButton(label: "الخروج من الحساب", secondary: true) { askSignOut = true }
                    danger
                    Button { shell.go("/privacy") } label: {
                        Text("سياسة الخصوصية").font(.app(size: 12.5, weight: .semibold)).foregroundColor(p.b600).underline()
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.plain)
                }
            }
        }
        .task { await load() }
        .sheet(item: $cropping) { c in
            AvatarCrop(image: c.image) { jpeg in Task { await uploadAvatar(jpeg) } }.environment(\.palette, p)
        }
        .onChange(of: avatarPick) { item in
            guard let item else { return }
            Task { await pickAvatar(item) }
        }
        .onChange(of: ijazaPick) { item in
            guard let item else { return }
            Task { await uploadIjazaImage(item) }
        }
        .fileImporter(isPresented: $pdfImport, allowedContentTypes: [.pdf]) { result in
            if case .success(let url) = result { Task { await uploadIjazaPDF(url) } }
        }
        .confirmationDialog("الخروج من حسابك على هذا الجهاز؟", isPresented: $askSignOut, titleVisibility: .visible) {
            Button("خروج", role: .destructive) { shell.signOut() }
            Button("إلغاء", role: .cancel) {}
        }
        .confirmationDialog("حذف حسابك نهائياً؟", isPresented: $askDelete, titleVisibility: .visible) {
            Button("متابعة", role: .destructive) { askDelete2 = true }
            Button("لا", role: .cancel) {}
        } message: {
            Text("تُمحى بياناتك كلُّها وسجلُّ أورادك، ولا رجعة في ذلك.")
        }
        .confirmationDialog("تأكيدٌ أخير", isPresented: $askDelete2, titleVisibility: .visible) {
            Button("حذف", role: .destructive) { Task { await deleteAccount() } }
            Button("رجوع", role: .cancel) {}
        } message: {
            Text("يُحذف الحساب الآن ولا يمكن استعادته.")
        }
    }

    // MARK: - الصورة — كبطاقة الموقع: الاسمُ والبريدُ وزرُّ التغيير، والصورةُ بجانبها

    private var head: some View {
        /* كالموقع: الصورةُ في البداية وسطَ البطاقة، وبجانبها الاسمُ والبريدُ وزرُّ الصورة وشرطُها */
        HStack(alignment: .center, spacing: 16) {
            Avatar(url: user.str("avatar_url"), size: 72)
            VStack(alignment: .leading, spacing: 0) {
                Text(user.str("full_name").isEmpty ? "عضو جديد" : user.str("full_name"))
                    .font(.display(size: 16, weight: .bold)).foregroundColor(p.b800)
                    .lineLimit(1)
                Text(user.str("email")).font(.app(size: 12)).foregroundColor(p.b500)
                    .lineLimit(1)
                    .environment(\.layoutDirection, .leftToRight)
                    .padding(.top, 2)
                PhotosPicker(selection: $avatarPick, matching: .images) {
                    Text(busy == "avatar" ? "جارٍ الرفع..." : user.str("avatar_url").isEmpty ? "أضف صورتك" : "تغيير الصورة")
                        .font(.app(size: 12, weight: .bold)).foregroundColor(p.b700)
                        .padding(.horizontal, 14).padding(.vertical, 6)
                        .background(RoundedRectangle(cornerRadius: 12).fill(p.b50))
                }
                .disabled(busy == "avatar")
                .padding(.top, 10)
                if user.str("avatar_url").isEmpty {
                    Text("يرجى وضع صورتك الشخصية حتى نتعرّف على جنابكم.")
                        .font(.app(size: 11)).foregroundColor(p.b600)
                        .fixedSize(horizontal: false, vertical: true)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.horizontal, 12).padding(.vertical, 8)
                        .background(RoundedRectangle(cornerRadius: 12).fill(p.sand50))
                        .padding(.top, 8)
                }
                Text("تُفحص الصورة قبل قبولها: لتكن صورةً حقيقيّةً لوجهك ظاهراً واضحاً. ولا تُقبل رسمٌ ولا شعارٌ ولا منظرٌ ولا لقطةُ شاشة، ولا صورةٌ يخفى فيها الوجه أو يكون فيها أكثرُ من شخص.")
                    .font(.app(size: 13.5, weight: .bold)).foregroundColor(p.errFg)
                    .lineSpacing(4)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.horizontal, 14).padding(.vertical, 10)
                    .background(RoundedRectangle(cornerRadius: 12).fill(p.errBg))
                    .overlay(RoundedRectangle(cornerRadius: 12).stroke(Color(hex: 0xFCA5A5), lineWidth: 1))
                    .padding(.top, 8)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(20)
        .card()
    }

    private static let required: [(String, String)] = [
        ("avatar_url", "الصورة الشخصية"), ("full_name", "الاسم الكامل"), ("phone", "رقم الهاتف"),
        ("birth_date", "تاريخ الميلاد"), ("nationality", "الجنسية"), ("country", "الدولة"),
        ("city", "المدينة"), ("occupation", "العمل"), ("study_level", "الدرجة العلمية"),
        ("marital_status", "الحالة الاجتماعية"),
    ]

    @ViewBuilder
    private var missingCard: some View {
        let missing = Self.required.filter { user.str($0.0).trimmingCharacters(in: .whitespaces).isEmpty }.map(\.1)
        if !missing.isEmpty {
            VStack(alignment: .leading, spacing: 6) {
                Text("أتمِمْ بياناتك ليُفتح لك الملتقى")
                    .font(.app(size: 14.5, weight: .bold)).foregroundColor(p.gold600)
                Text("بقيت \(missing.count) خانات إلزامية: \(missing.joined(separator: "، ")). ولا تبلغ أقسامَ الملتقى حتى تُتمّها.")
                    .font(.app(size: 12.5)).foregroundColor(p.b700)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .padding(14)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(RoundedRectangle(cornerRadius: 16).fill(p.gold500.opacity(0.12)))
        }
    }

    // MARK: - البريدُ وجوجلُ وكلمةُ المرور — بطاقةٌ لكلٍّ كالموقع

    private func rowCard<Content: View>(_ title: String, _ sub: String, button: String?, tap: (() -> Void)?, @ViewBuilder extra: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .top) {
                VStack(alignment: .leading, spacing: 3) {
                    Text(title).font(.display(size: 15, weight: .bold)).foregroundColor(p.b800)
                    if !sub.isEmpty {
                        Text(sub).font(.app(size: 12)).foregroundColor(p.b500)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                if let button, let tap {
                    Button(action: tap) {
                        Text(button).font(.app(size: 12, weight: .semibold)).foregroundColor(p.b700)
                            .padding(.horizontal, 12).padding(.vertical, 7)
                            .background(RoundedRectangle(cornerRadius: 12).fill(p.b50))
                    }
                    .buttonStyle(Pressable())
                }
            }
            extra()
        }
        .padding(18)
        .frame(maxWidth: .infinity, alignment: .leading)
        .card()
    }

    private var emailCard: some View {
        rowCard("البريد الإلكتروني", user.str("email"), button: showEmail ? "إلغاء" : "تغيير البريد",
                tap: { showEmail.toggle(); emailNote = "" }) {
            if showEmail {
                plain("البريد الجديد", $newEmail, keyboard: .emailAddress)
                secure("كلمة المرور (للتأكيد)", $emailPw)
                FormNote(text: emailNote, ok: emailNote.hasPrefix("تم"))
                WideButton(label: "حفظ البريد الجديد", busy: busy == "email") { Task { await changeEmail() } }
            }
        }
    }

    @ViewBuilder
    private var googleCard: some View {
        if !googleClient.isEmpty {
            rowCard("الدخول بحساب جوجل",
                    google ? "✓ حسابك مربوطٌ بجوجل — تدخل به من صفحة الدخول بزرّ «المتابعة باستخدام Google»."
                           : "اربط حسابك بجوجل فتدخل به بلمسةٍ دون كلمة مرور.",
                    button: nil, tap: nil) {
                if google {
                    Button { Task { await unlinkGoogle() } } label: {
                        Text(busy == "google" ? "…" : "فكّ الربط").font(.app(size: 12.5, weight: .semibold))
                            .foregroundColor(p.errFg).underline()
                    }
                    .buttonStyle(.plain)
                } else {
                    WideButton(label: busy == "google" ? "ننتظر جوجل…" : "اربط حسابي بجوجل", busy: busy == "google", secondary: true) {
                        linkGoogle()
                    }
                }
            }
        }
    }

    @ViewBuilder
    private var blockedCard: some View {
        if !blocked.isEmpty {
            Panel(title: "الأعضاء المحظورون", note: "لا ترى رسائلهم في الغرف، ولا يراسلونك ولا تراسلهم.") {
                ForEach(blocked) { b in
                    HStack(spacing: 10) {
                        Face(name: b.name, url: b.avatar, size: 32)
                        Text(b.name).font(.app(size: 14, weight: .semibold)).foregroundColor(p.b800).lineLimit(1)
                        Spacer()
                        PillButton(label: "إلغاء الحظر") { Task { await unblock(b.id) } }
                    }
                }
            }
        }
    }

    private var passwordCard: some View {
        rowCard("كلمة المرور", "عند تغييرها تُنهى الجلسات المفتوحة على أجهزتك الأخرى",
                button: showPw ? "إلغاء" : "تغيير كلمة المرور", tap: { showPw.toggle(); pwNote = "" }) {
            if showPw {
                secure("كلمة المرور الحالية", $pwNow)
                secure("كلمة المرور الجديدة (6 أحرف على الأقل)", $pwNew)
                secure("تأكيد كلمة المرور الجديدة", $pwAgain)
                FormNote(text: pwNote, ok: pwNote.hasPrefix("تم"))
                WideButton(label: "حفظ كلمة المرور", busy: busy == "pw") { Task { await changePassword() } }
            }
        }
    }

    private var notifyLink: some View {
        Button { shell.go("/notifications") } label: {
            HStack(spacing: 12) {
                Image(systemName: "bell")
                    .font(.app(size: 18)).foregroundColor(p.b600)
                    .frame(width: 44, height: 44)
                    .background(RoundedRectangle(cornerRadius: 12).fill(p.b50))
                VStack(alignment: .leading, spacing: 2) {
                    Text("التنبيهات").font(.display(size: 14, weight: .bold)).foregroundColor(p.b700)
                    Text("تفعيل الإشعارات على جهازك، وما يصلك منها، ومواعيد تذكير الأوراد.")
                        .font(.app(size: 12)).foregroundColor(p.b500)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                Text("‹").foregroundColor(p.b300)
            }
            .padding(18)
            .card()
        }
        .buttonStyle(Pressable())
    }

    /// حجمُ الخطّ — يُحفظ في الحساب فيتبع صاحبَه في صفحات الموقع (`/api/me/font`).
    private var fontCard: some View {
        let now = user.int("font_scale", 100)
        return VStack(alignment: .leading, spacing: 10) {
            Text("حجم الخط").font(.display(size: 14, weight: .bold)).foregroundColor(p.b700)
            Text("يُطبَّق على الموقع كلّه، ويُحفظ في حسابك فيتبعك على أجهزتك.")
                .font(.app(size: 11)).foregroundColor(p.b500)
            HStack(spacing: 8) {
                ForEach([(90, "صغير"), (100, "عادي"), (115, "كبير"), (130, "كبير جداً")], id: \.0) { v, label in
                    let on = now == v
                    /* كالموقع: المختارُ بحافّةٍ خضراء وخلفيّةٍ فاتحة، و«أ» بقدر الخطّ */
                    Button { Task { await setFont(v) } } label: {
                        VStack(spacing: 4) {
                            Text("أ").font(.display(size: 16 * CGFloat(v) / 100, weight: .bold))
                            Text(label).font(.app(size: 11, weight: .semibold))
                        }
                        .foregroundColor(on ? p.b800 : p.b600)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 10)
                        .background(RoundedRectangle(cornerRadius: 12).fill(on ? p.b50 : Color.clear))
                        .overlay(RoundedRectangle(cornerRadius: 12).stroke(on ? p.b600 : p.b100, lineWidth: 1))
                    }
                    .buttonStyle(Pressable())
                }
            }
        }
        .padding(18)
        .frame(maxWidth: .infinity, alignment: .leading)
        .card()
    }

    // MARK: - البيانات

    private var basics: some View {
        Panel(title: "البيانات الأساسية") {
            field("الاسم الكامل *", "full_name", hint: "مثال: محمد أحمد")
            if user.str("role") == "admin" {
                field("لقبك كما يظهر في بطاقتك", "title", hint: "مثال: مشرف الحلقات")
            }
            field("رقم الهاتف *", "phone", hint: "+90 5xx xxx xx xx", keyboard: .phonePad, ltr: true)
            birthRow
            nationalityRow
            choice("الحالة الاجتماعية *", "marital_status", lists.marital, empty: "لم يتم التحديد")
            area("نبذة عنك", "bio", hint: "تعريف مختصر يظهر لإخوانك في الملتقى")
        }
    }

    private var place: some View {
        Panel(title: "الموقع الجغرافي") {
            choice("الدولة *", "country", lists.countries, empty: "اختر الدولة") { user["city"] = "" }
            let cities = lists.cities[user.str("country")] ?? []
            if cities.isEmpty {
                field("المدينة *", "city", hint: user.str("country").isEmpty ? "اختر الدولة أوّلاً" : "اسم المدينة")
            } else {
                choice("المدينة *", "city", cities, empty: "اختر المدينة")
            }
            VStack(alignment: .leading, spacing: 4) {
                label("وقتُ العصر — على أيّ مذهب؟")
                Menu {
                    Button("الجمهور — إذا صار ظلُّ الشيء مثلَه") { user["asr_madhhab"] = "" }
                    Button("الحنفيّة — إذا صار ظلُّ الشيء مثليه") { user["asr_madhhab"] = "hanafi" }
                } label: {
                    SelectBox(text: user.str("asr_madhhab") == "hanafi" ? "الحنفيّة — إذا صار ظلُّ الشيء مثليه" : "الجمهور — إذا صار ظلُّ الشيء مثلَه", wide: true)
                }
                Text("عليه يُحسب وقتُ العصر في صفحة الأوراد. وأوقاتُ الصلاة تُؤخذ من مدينتك ومن منطقتك الزمنيّة — وهذه تُضبط في صفحة «إعدادات الصلاة».")
                    .font(.app(size: 11)).foregroundColor(p.b500)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    private var study: some View {
        Panel(title: "الدراسة الجامعية والتخصصات الدينية والعمل") {
            Group {
                choice("الدرجة العلمية *", "study_level", lists.degrees, empty: "غير محدّدة")
                suggest("التخصص الدراسي", "study_major", lists.majors)
                suggest("التخصص في العلوم الشرعية (إن وجد)", "specialty", lists.specialties)
                suggest("العمل *", "occupation", lists.occupations)
                field("تفاصيل العمل", "occupation_details", hint: "المسمّى الوظيفي، ومكان العمل… (اختياري)")
                hifzRow
            }
            Group {
                VStack(alignment: .leading, spacing: 4) {
                    label("دخول الخلوة")
                    Menu {
                        Button("لم أدخل الخلوة بعد") { user["khalwa"] = false }
                        Button("دخلت الخلوة") { user["khalwa"] = true }
                    } label: { SelectBox(text: user.bool("khalwa") ? "دخلت الخلوة" : "لم أدخل الخلوة بعد", wide: true) }
                    Text("إن كنت دخلتها فاخترها هنا.").font(.app(size: 11)).foregroundColor(p.b500)
                }
                yearRow
                field("الإجازات", "ijazat", hint: "إجازة برواية حفص، إجازة في الحديث ...")
                ijazaFiles
                area("الكتب التي تمّت دراستها على \(lists.sheikh)", "books_studied", hint: "اذكر الكتب التي درستها...")
            }
        }
    }

    private var socials: some View {
        Panel(title: "مواقع التواصل", note: "اكتب اسم المستخدم أو الرابط الكامل — تظهر لإخوانك في صفحتك الشخصية.") {
            field("تيليجرام", "telegram", hint: "", ltr: true)
            field("إنستغرام", "instagram", hint: "", ltr: true)
            field("فيسبوك", "facebook", hint: "", ltr: true)
            field("إكس (تويتر)", "twitter", hint: "", ltr: true)
            field("موقع أو رابط آخر", "website", hint: "https://", ltr: true)
        }
    }

    // MARK: - الإجازات — داخل قسم الدراسة كالموقع

    private var ijazaFiles: some View {
        let files = user.strings("ijaza_files")
        return VStack(alignment: .leading, spacing: 8) {
            label("صور الإجازات أو ملفات PDF")
            HStack(spacing: 8) {
                PhotosPicker(selection: $ijazaPick, matching: .images) {
                    Text("إضافة ملف").font(.app(size: 12.5, weight: .semibold)).foregroundColor(p.b700)
                        .padding(.horizontal, 14).padding(.vertical, 8)
                        .background(RoundedRectangle(cornerRadius: 12).fill(p.b50))
                }
                Button { pdfImport = true } label: {
                    Text("إضافة PDF").font(.app(size: 12.5, weight: .semibold)).foregroundColor(p.b700)
                        .padding(.horizontal, 14).padding(.vertical, 8)
                        .background(RoundedRectangle(cornerRadius: 12).fill(p.b50))
                }
                if busy == "ijaza" { ProgressView() }
            }
            .disabled(busy == "ijaza")
            if files.isEmpty {
                Text("لم تُضف ملفاً بعد. تُقبل الصور وملفات PDF.").font(.app(size: 11.5)).foregroundColor(p.b500)
            }
            ForEach(Array(files.enumerated()), id: \.offset) { i, f in
                HStack {
                    Button { if let u = absURL(f) { openURL(u) } } label: {
                        Text((f.lowercased().hasSuffix(".pdf") ? "📄 ملف PDF" : "🖼️ صورة إجازة") + " \(i + 1)")
                            .font(.app(size: 13, weight: .semibold)).foregroundColor(p.b600)
                    }
                    Spacer()
                    Button("حذف") { Task { await removeIjaza(f) } }
                        .font(.app(size: 12, weight: .semibold)).foregroundColor(p.errFg)
                        .disabled(busy == "ijaza")
                }
            }
            FormNote(text: ijazaNote)
        }
    }

    // MARK: - حذف الحساب — كبطاقة الموقع

    private var danger: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("حذف الحساب").font(.app(size: 15, weight: .bold)).foregroundColor(Color(hex: 0xB91C1C))
            Text("يُمحى حسابك وبياناتك كلُّها: اسمك وبريدك وهاتفك وصورتك وملفُّك وسجلُّ أورادك. وتبقى رسائلُك في الغرف باسم «عضو محذوف» فلا ينقطع سياقُ المحادثات. ولا رجعة في الحذف.")
                .font(.app(size: 12)).foregroundColor(p.b600)
                .fixedSize(horizontal: false, vertical: true)
            Button("تفاصيل الحذف") { shell.go("/delete-account") }
                .font(.app(size: 12, weight: .semibold)).foregroundColor(p.primary)
            Button { askDelete = true } label: {
                Text(busy == "delete" ? "جارٍ الحذف…" : "حذف حسابي نهائياً")
                    .font(.app(size: 14, weight: .bold)).foregroundColor(.white)
                    .padding(.horizontal, 16).padding(.vertical, 10)
                    .background(RoundedRectangle(cornerRadius: 12).fill(Color(hex: 0xDC2626)))
            }
            .buttonStyle(Pressable())
            .disabled(busy == "delete")
        }
        .padding(18)
        .frame(maxWidth: .infinity, alignment: .leading)
        .card(edge: Color(hex: 0xFECACA))
    }

    private func setFont(_ v: Int) async {
        user["font_scale"] = v
        _ = try? await Net.send("POST", "/api/me/font", ["scale": v])
        /* يُقرأ الحجمُ الجديد فيكبر به التطبيقُ كلُّه في الحال — كما يكبر الموقع */
        await repo.refresh()
    }

    // MARK: - حقول

    private func bind(_ k: String) -> Binding<String> {
        Binding(get: { user.str(k) }, set: { user[k] = $0 })
    }

    /// كـ`.label` في الموقع: ١٢ عريضاً، والنجمةُ حمراء.
    private func label(_ t: String) -> some View {
        let required = t.hasSuffix(" *")
        let name = required ? String(t.dropLast(2)) : t
        return (Text(name).foregroundColor(p.b700) + Text(required ? " *" : "").foregroundColor(Color(hex: 0xEF4444)))
            .font(.app(size: 12, weight: .semibold))
            .padding(.bottom, 2)
    }

    /// كـ`.input` في الموقع: أبيضُ بحافّةٍ خضراءَ فاتحة.
    private func boxed<V: View>(_ v: V) -> some View {
        v.font(.app(size: 14))
            .padding(.horizontal, 14).padding(.vertical, 10)
            .background(RoundedRectangle(cornerRadius: 12).fill(p.surface))
            .overlay(RoundedRectangle(cornerRadius: 12).stroke(p.b200, lineWidth: 1))
    }

    private func field(_ title: String, _ k: String, hint: String = "", keyboard: UIKeyboardType = .default, ltr: Bool = false) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            label(title)
            boxed(
                TextField(hint, text: bind(k))
                    .keyboardType(keyboard)
                    .autocorrectionDisabled(ltr)
                    .textInputAutocapitalization(ltr ? .never : .sentences)
                    .environment(\.layoutDirection, ltr ? .leftToRight : .rightToLeft)
            )
        }
    }

    private func area(_ title: String, _ k: String, hint: String) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            label(title)
            boxed(TextField(hint, text: bind(k), axis: .vertical).lineLimit(2...8))
        }
    }

    private func plain(_ title: String, _ value: Binding<String>, keyboard: UIKeyboardType = .default) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            label(title)
            boxed(
                TextField("", text: value)
                    .keyboardType(keyboard)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .environment(\.layoutDirection, .leftToRight)
            )
        }
    }

    private func secure(_ title: String, _ value: Binding<String>) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            label(title)
            boxed(SecureField("", text: value).environment(\.layoutDirection, .leftToRight))
        }
    }

    /// اختيارٌ من قائمةٍ مغلقة.
    private func choice(_ title: String, _ k: String, _ options: [String], empty: String, changed: (() -> Void)? = nil) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            label(title)
            Menu {
                ForEach(options, id: \.self) { o in
                    Button(o) {
                        user[k] = o
                        changed?()
                    }
                }
            } label: {
                HStack {
                    Text(user.str(k).isEmpty ? empty : user.str(k))
                        .foregroundColor(user.str(k).isEmpty ? p.b400 : p.b800)
                    Spacer()
                    Image(systemName: "chevron.down").font(.app(size: 11, weight: .bold)).foregroundColor(p.b400)
                }
                .font(.app(size: 14))
                .padding(.horizontal, 12).padding(.vertical, 10)
                .background(RoundedRectangle(cornerRadius: 12).fill(p.b50))
            }
        }
    }

    /// نصٌّ يُكتب، ومعه اقتراحاتٌ تُختار — كـ`SelectOrOther` في الموقع.
    private func suggest(_ title: String, _ k: String, _ options: [String]) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            label(title)
            HStack(spacing: 6) {
                boxed(TextField("اكتب أو اختر", text: bind(k)))
                if !options.isEmpty {
                    Menu {
                        ForEach(options, id: \.self) { o in Button(o) { user[k] = o } }
                    } label: {
                        Image(systemName: "list.bullet")
                            .foregroundColor(p.b600)
                            .frame(width: 42, height: 42)
                            .background(RoundedRectangle(cornerRadius: 12).fill(p.b50))
                    }
                }
            }
        }
    }

    private var birthRow: some View {
        let raw = user.str("birth_date")
        let date = Binding<Date>(
            get: {
                let f = DateFormatter()
                f.calendar = Calendar(identifier: .gregorian)
                f.locale = Locale(identifier: "en_US_POSIX")
                f.dateFormat = "yyyy-MM-dd"
                return f.date(from: String(raw.prefix(10))) ?? f.date(from: "1990-01-01") ?? Date()
            },
            set: { d in
                let f = DateFormatter()
                f.calendar = Calendar(identifier: .gregorian)
                f.locale = Locale(identifier: "en_US_POSIX")
                f.dateFormat = "yyyy-MM-dd"
                user["birth_date"] = f.string(from: d)
            }
        )
        return VStack(alignment: .leading, spacing: 4) {
            label("تاريخ الميلاد")
            HStack {
                if raw.isEmpty {
                    Button("تحديد") { user["birth_date"] = "1990-01-01" }
                        .font(.app(size: 14, weight: .semibold))
                } else {
                    DatePicker("", selection: date, in: ...Date(), displayedComponents: .date)
                        .labelsHidden()
                        .environment(\.calendar, Calendar(identifier: .gregorian))
                }
                Spacer()
            }
        }
    }

    private var nationalityRow: some View {
        let current = user.str("nationality")
            .components(separatedBy: lists.sep)
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty }
        return VStack(alignment: .leading, spacing: 6) {
            label("الجنسية")
            if !current.isEmpty {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 6) {
                        ForEach(current, id: \.self) { n in
                            Button {
                                user["nationality"] = current.filter { $0 != n }.joined(separator: lists.sep)
                            } label: {
                                FilterChip(label: n, on: true, icon: "xmark")
                            }
                        }
                    }
                }
            }
            if current.count < lists.maxNationalities {
                Menu {
                    ForEach(lists.nationalities.filter { !current.contains($0) }, id: \.self) { n in
                        Button(n) { user["nationality"] = (current + [n]).joined(separator: lists.sep) }
                    }
                } label: {
                    FilterChip(label: current.isEmpty ? "اختر الجنسية" : "إضافة جنسية", on: false, icon: "plus")
                }
            }
        }
    }

    private var hifzRow: some View {
        let juz = user.int("hifz_juz")
        let text = juz > 0 ? (lists.hifz.first { $0.juz == juz }?.label ?? "\(juz) جزءاً") : "لم يتم التحديد"
        return VStack(alignment: .leading, spacing: 4) {
            label("مقدار الحفظ من القرآن")
            Menu {
                Button("لم يتم التحديد") { user["hifz_juz"] = NSNull() }
                ForEach(lists.hifz) { h in Button(h.label) { user["hifz_juz"] = h.juz } }
            } label: {
                HStack {
                    Text(text).foregroundColor(juz > 0 ? p.b800 : p.b400)
                    Spacer()
                    Image(systemName: "chevron.down").font(.app(size: 11, weight: .bold)).foregroundColor(p.b400)
                }
                .font(.app(size: 14))
                .padding(.horizontal, 12).padding(.vertical, 10)
                .background(RoundedRectangle(cornerRadius: 12).fill(p.b50))
            }
        }
    }

    private var yearRow: some View {
        VStack(alignment: .leading, spacing: 4) {
            label("سنة بداية السلوك")
            boxed(
                TextField("مثال: 2015", text: Binding(
                    get: { user.int("joined_year") > 0 ? String(user.int("joined_year")) : "" },
                    set: { v in
                        let digits = v.filter(\.isNumber)
                        if let n = Int(digits.prefix(4)), n > 0 { user["joined_year"] = n } else { user["joined_year"] = NSNull() }
                    }
                ))
                .keyboardType(.numberPad)
                .environment(\.layoutDirection, .leftToRight)
            )
        }
    }

    // MARK: - النداءات

    private func load() async {
        if Demo.on {
            user = Demo.profile()
            loaded = true
            return
        }
        do {
            let o = try await Net.get("/api/me")
            guard let u = o.obj("user") else { throw ApiError(code: 401, message: "انتهت الجلسة") }
            user = u
            loaded = true
            error = ""
        } catch {
            if !loaded { self.error = Net.message(error) }
            return
        }
        if lists.countries.isEmpty, let l = try? await Net.get("/api/app/v1/lists") {
            lists = PickLists.parse(l)
        }
        if let g = try? await Net.get("/api/me/oauth") {
            google = g.bool("google")
            googleClient = g.str("google_client")
        }
        if let b = try? await Net.get("/api/me/blocks") {
            blocked = b.arr("rows").map { BlockedRow(id: $0.str("id"), name: $0.str("full_name"), avatar: $0.str("avatar_url")) }
        }
    }

    private func save() async {
        busy = "save"
        note = ""
        defer { busy = "" }
        do {
            let o = try await Net.send("PATCH", "/api/me", user)
            if let u = o.obj("user") { user = u }
            note = "تم حفظ بياناتك بنجاح."
            noteOk = true
            Task { await repo.refreshAll() }
        } catch {
            note = Net.message(error)
            noteOk = false
        }
    }

    /// تُقرأ الصورةُ وتُصغَّر، ثمّ يضبطها صاحبُها في الدائرة قبل رفعها.
    private func pickAvatar(_ item: PhotosPickerItem) async {
        note = ""
        defer { avatarPick = nil }
        guard let data = try? await item.loadTransferable(type: Data.self), let img = UIImage(data: data),
              let small = Pic.shrink(img, side: 1600).flatMap(UIImage.init(data:))
        else {
            note = "تعذّر قراءة الصورة"
            noteOk = false
            return
        }
        cropping = Croppable(image: small)
    }

    private func uploadAvatar(_ jpeg: Data) async {
        busy = "avatar"
        note = ""
        defer { busy = "" }
        do {
            let o = try await Net.upload("/api/me/avatar", data: jpeg, filename: "avatar.jpg", mime: "image/jpeg")
            user["avatar_url"] = o.str("avatar_url")
            note = "تم تحديث الصورة."
            noteOk = true
            Task { await repo.refreshAll() }
        } catch {
            note = Net.message(error)
            noteOk = false
        }
    }

    private func uploadIjazaImage(_ item: PhotosPickerItem) async {
        busy = "ijaza"
        ijazaNote = ""
        defer {
            busy = ""
            ijazaPick = nil
        }
        guard let data = try? await item.loadTransferable(type: Data.self),
              let img = UIImage(data: data), let jpeg = Pic.shrink(img)
        else {
            ijazaNote = "تعذّر قراءة الصورة"
            return
        }
        await sendIjaza(jpeg, name: "ijaza.jpg", mime: "image/jpeg")
    }

    private func uploadIjazaPDF(_ url: URL) async {
        busy = "ijaza"
        ijazaNote = ""
        defer { busy = "" }
        let ok = url.startAccessingSecurityScopedResource()
        defer { if ok { url.stopAccessingSecurityScopedResource() } }
        guard let data = try? Data(contentsOf: url) else {
            ijazaNote = "تعذّر قراءة الملفّ"
            return
        }
        await sendIjaza(data, name: url.lastPathComponent, mime: "application/pdf")
    }

    private func sendIjaza(_ data: Data, name: String, mime: String) async {
        do {
            let o = try await Net.upload("/api/me/ijaza", data: data, filename: name, mime: mime)
            user["ijaza_files"] = o.strings("ijaza_files")
        } catch {
            ijazaNote = Net.message(error)
        }
    }

    private func removeIjaza(_ f: String) async {
        busy = "ijaza"
        defer { busy = "" }
        var safe = CharacterSet.urlQueryAllowed
        safe.remove(charactersIn: "&+=#?")
        let q = f.addingPercentEncoding(withAllowedCharacters: safe) ?? f
        do {
            _ = try await Net.send("DELETE", "/api/me/ijaza?url=\(q)")
            user["ijaza_files"] = user.strings("ijaza_files").filter { $0 != f }
        } catch {
            ijazaNote = Net.message(error)
        }
    }

    private func linkGoogle() {
        busy = "google"
        note = ""
        SignIn.shared.reply = { result in
            guard (result["ok"] as? Bool) == true, let token = result["credential"] as? String else {
                busy = ""
                if (result["error"] as? String) != "cancel" {
                    note = "لم يكتمل الربط بحساب جوجل — أعد المحاولة"
                    noteOk = false
                }
                return
            }
            Task {
                let err = await repo.linkGoogle(token)
                busy = ""
                if let err {
                    note = err
                    noteOk = false
                } else {
                    google = true
                }
            }
        }
        SignIn.shared.google()
    }

    private func unlinkGoogle() async {
        busy = "google"
        defer { busy = "" }
        do {
            let o = try await Net.send("DELETE", "/api/me/oauth?provider=google")
            google = o.bool("google")
        } catch {
            note = Net.message(error)
            noteOk = false
        }
    }

    private func unblock(_ id: String) async {
        do {
            _ = try await Net.send("DELETE", "/api/me/blocks?user_id=\(id)")
            blocked.removeAll { $0.id == id }
        } catch {
            note = Net.message(error)
            noteOk = false
        }
    }

    private func changeEmail() async {
        guard !newEmail.isEmpty, !emailPw.isEmpty else {
            emailNote = "اكتب البريد الجديد وكلمة المرور"
            return
        }
        busy = "email"
        defer { busy = "" }
        do {
            _ = try await Net.send("POST", "/api/me/email", ["email": newEmail, "password": emailPw])
            user["email"] = newEmail
            newEmail = ""
            emailPw = ""
            emailNote = "تم تغيير البريد. استعمله في الدخول المرّة القادمة."
        } catch {
            emailNote = Net.message(error)
        }
    }

    private func changePassword() async {
        guard !pwNow.isEmpty, !pwNew.isEmpty else {
            pwNote = "اكتب كلمة المرور الحالية والجديدة"
            return
        }
        guard pwNew == pwAgain else {
            pwNote = "كلمتا المرور غير متطابقتين"
            return
        }
        busy = "pw"
        defer { busy = "" }
        do {
            _ = try await Net.send("POST", "/api/me/password", ["current_password": pwNow, "new_password": pwNew])
            pwNow = ""
            pwNew = ""
            pwAgain = ""
            pwNote = "تم تغيير كلمة المرور."
        } catch {
            pwNote = Net.message(error)
        }
    }

    private func deleteAccount() async {
        busy = "delete"
        do {
            _ = try await Net.send("DELETE", "/api/me/account")
            await Push.forget()
            shell.afterDelete()
        } catch {
            busy = ""
            note = Net.message(error)
            noteOk = false
        }
    }
}

struct HifzOpt: Identifiable, Hashable {
    let juz: Int
    let label: String
    var id: Int { juz }
}

struct BlockedRow: Identifiable, Hashable {
    let id: String
    let name: String
    let avatar: String
}
