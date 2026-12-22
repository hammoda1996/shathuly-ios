import SwiftUI

/// سؤالٌ من أسئلة التجهيز للخلوة (`/api/khalwa`).
struct KhalwaQ: Identifiable, Hashable {
    let id: String
    let question: String
    let hint: String
    let choice: Bool
    let options: [String]
    let required: Bool
}

/// الخلوةُ أصليّةً — كـ`KhalwaScreen.kt`: حالُ طلبه إن كان، وإلّا أسئلةُ التجهيز
/// يُجيب عنها ويرسل طلبَه.
struct KhalwaView: View {
    @Environment(\.palette) private var p

    @State private var loaded = false
    @State private var error = ""
    @State private var questions: [KhalwaQ] = []
    @State private var answers: [String: String] = [:]
    @State private var isKhalwa = false
    @State private var open = true
    @State private var status = ""
    @State private var reqNote = ""
    @State private var sentAt = ""
    @State private var busy = false
    @State private var note = ""
    @State private var noteOk = false

    @EnvironmentObject private var shell: Shell
    @State private var done = false

    /// يُرسل من ليس من أهل الخلوة، والبابُ مفتوح، ولا طلبَ له ينتظر — كالموقع.
    private var canSend: Bool { !isKhalwa && open && status != "pending" && !done }

    var body: some View {
        SubPage(title: "التجهيز للخلوة", refresh: { await load() }) {
            if !loaded {
                EmptyCard(text: error.isEmpty ? "جارٍ الجلب…" : error)
            } else {
                headCard
                if questions.isEmpty {
                    EmptyCard(text: "لم يضع الإشراف أسئلة التجهيز بعد.")
                } else {
                    ForEach(Array(questions.enumerated()), id: \.element.id) { i, q in
                        question(i + 1, q)
                    }
                    if !note.isEmpty && !noteOk {
                        Text(note).font(.app(size: 12)).foregroundColor(Color(hex: 0xB91C1C))
                            .fixedSize(horizontal: false, vertical: true)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(.horizontal, 12).padding(.vertical, 8)
                            .background(RoundedRectangle(cornerRadius: 12).fill(Color(hex: 0xFEF2F2)))
                    }
                    if canSend {
                        WideButton(label: busy ? "جارٍ الإرسال..." : "إرسال طلب الخلوة إلى الشيخ", busy: busy) {
                            Task { await send() }
                        }
                    } else if isKhalwa || status == "pending" {
                        Text(isKhalwa ? "أنت من أهل الخلوة، ولا حاجة لطلب جديد." : "طلبك قيد النظر عند الإشراف — ستصلك إجابته بإذن الله.")
                            .font(.app(size: 12)).foregroundColor(p.b500)
                            .multilineTextAlignment(.center)
                            .frame(maxWidth: .infinity)
                            .padding(16)
                            .card()
                    }
                }
                Button { shell.go("/dashboard") } label: {
                    Text("العودة إلى الرئيسية").font(.app(size: 12)).foregroundColor(p.b500)
                        .underline().frame(maxWidth: .infinity)
                }
                .buttonStyle(.plain)
            }
        }
        .task { await load() }
    }

    /// بطاقةُ الرأس كالموقع: شريطٌ أخضر، ثمّ حالُ الطلب، ثمّ «متوقّفة» أو «وصل طلبك».
    private var headCard: some View {
        VStack(alignment: .leading, spacing: 0) {
            VStack(alignment: .leading, spacing: 4) {
                Text(isKhalwa ? "أنت من أهل الخلوة" : "طلب دخول الخلوة")
                    .font(.display(size: 18, weight: .bold)).foregroundColor(.white)
                Text(isKhalwa ? "بارك الله فيك. هذه الصفحة للتذكير بما يُستعدّ به."
                              : "أجب عمّا يلي بصدق وتأنٍّ، ثم أرسل طلبك إلى الشيخ، وانتظر جوابه.")
                    .font(.app(size: 12)).foregroundColor(.white.opacity(0.9))
                    .fixedSize(horizontal: false, vertical: true)
            }
            .padding(20)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(p.primary)
            if !status.isEmpty { statusRow }
            if !open && !isKhalwa {
                strip("طلبات الخلوة متوقفة الآن — يُفتح البابُ بإذن الله حين يحين موعدها.", p.sand100.opacity(0.7))
            }
            if done {
                strip("وصل طلبك إلى الشيخ، وسيصلك إشعار بجوابه بإذن الله.", p.b50.opacity(0.6))
            }
        }
        .card()
    }

    private func strip(_ text: String, _ bg: Color) -> some View {
        Text(text).font(.app(size: 14)).foregroundColor(p.b700)
            .lineSpacing(4)
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(16)
            .background(bg)
            .overlay(alignment: .bottom) { Rectangle().fill(p.b50).frame(height: 1) }
    }

    private var statusRow: some View {
        let (label, fg, bg): (String, Color, Color) = {
            switch status {
            case "approved": return ("مقبول", Color(hex: 0x047857), Color(hex: 0xD1FAE5))
            case "rejected": return ("لم يُقبل بعد", Color(hex: 0xB91C1C), Color(hex: 0xFEE2E2))
            default: return ("قيد النظر", p.gold600, p.gold500.opacity(0.15))
            }
        }()
        return VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                Text(label).font(.app(size: 12, weight: .medium)).foregroundColor(fg)
                    .padding(.horizontal, 10).padding(.vertical, 4)
                    .background(Capsule().fill(bg))
                if !sentAt.isEmpty {
                    Text("أُرسل في \(Clock.pretty(String(sentAt.prefix(10))))")
                        .font(.app(size: 11)).foregroundColor(p.b400)
                }
            }
            if !reqNote.isEmpty {
                (Text("جواب الإشراف: ").bold() + Text(reqNote))
                    .font(.app(size: 12)).foregroundColor(p.b700)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, 12).padding(.vertical, 8)
                    .background(RoundedRectangle(cornerRadius: 12).fill(p.b50.opacity(0.7)))
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .overlay(alignment: .bottom) { Rectangle().fill(p.b50).frame(height: 1) }
    }

    private func question(_ n: Int, _ q: KhalwaQ) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            (Text("\u{200F}\(n). \(q.question)").foregroundColor(p.b800)
                + Text(q.required ? " *" : "").foregroundColor(Color(hex: 0xEF4444)))
                .font(.display(size: 14, weight: .bold))
                .fixedSize(horizontal: false, vertical: true)
            if !q.hint.isEmpty {
                Text(q.hint).font(.app(size: 11)).foregroundColor(p.b500)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.top, 4)
            }
            if q.choice {
                VStack(spacing: 6) {
                    ForEach(q.options, id: \.self) { o in
                        let on = answers[q.id] == o
                        /* كالموقع: خيارٌ في صفٍّ بحافّة، والمختارُ بحافّةٍ خضراءَ وخلفيّةٍ خفيفة */
                        Button { answers[q.id] = o } label: {
                            HStack(spacing: 10) {
                                Image(systemName: on ? "largecircle.fill.circle" : "circle")
                                    .font(.app(size: 16))
                                    .foregroundColor(on ? p.b600 : p.b300)
                                Text(o).font(.app(size: 14, weight: on ? .semibold : .regular))
                                    .foregroundColor(on ? p.b800 : p.b700)
                                Spacer(minLength: 0)
                            }
                            .padding(.horizontal, 12).padding(.vertical, 10)
                            .background(RoundedRectangle(cornerRadius: 12).fill(on ? p.primary.opacity(0.1) : Color.clear))
                            .overlay(RoundedRectangle(cornerRadius: 12).stroke(on ? p.primary : p.b100, lineWidth: 1))
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .disabled(!canSend)
                    }
                }
                .padding(.top, 12)
            } else {
                TextField("اكتب جوابك هنا...", text: Binding(
                    get: { answers[q.id] ?? "" },
                    set: { answers[q.id] = $0 }
                ), axis: .vertical)
                .lineLimit(3...8)
                .font(.app(size: 14))
                .disabled(!canSend)
                .padding(.horizontal, 14).padding(.vertical, 10)
                .background(RoundedRectangle(cornerRadius: 12).fill(p.surface))
                .overlay(RoundedRectangle(cornerRadius: 12).stroke(p.b200, lineWidth: 1))
                .padding(.top, 12)
            }
        }
        .padding(20)
        .frame(maxWidth: .infinity, alignment: .leading)
        .card()
    }

    private func load() async {
        if Demo.on {
            loaded = true
            return
        }
        do {
            let o = try await Net.get("/api/khalwa")
            questions = o.arr("questions").map {
                KhalwaQ(id: $0.str("id"), question: $0.str("question"), hint: $0.str("hint"),
                        choice: $0.str("kind") == "choice", options: $0.strings("options"),
                        required: $0.bool("required"))
            }
            isKhalwa = o.bool("khalwa")
            open = o.bool("open", true)
            if let r = o.obj("request") {
                status = r.str("status")
                reqNote = r.str("note")
                sentAt = r.str("created_at")
                if status == "pending" {
                    for a in o.arr("answers") { answers[a.str("question_id")] = a.str("answer") }
                }
            } else {
                status = ""
            }
            loaded = true
            error = ""
        } catch {
            if !loaded { self.error = Net.message(error) }
        }
    }

    private func send() async {
        for q in questions where q.required && (answers[q.id] ?? "").trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            note = "لم تُجب عن: \(q.question)"
            noteOk = false
            return
        }
        busy = true
        defer { busy = false }
        let list: [[String: Any]] = questions.map { ["question_id": $0.id, "answer": answers[$0.id] ?? ""] }
        do {
            _ = try await Net.send("POST", "/api/khalwa", ["answers": list])
            note = ""
            noteOk = true
            done = true
            await load()
        } catch {
            note = Net.message(error)
            noteOk = false
        }
    }
}
