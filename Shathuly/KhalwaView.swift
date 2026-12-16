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

    var body: some View {
        SubPage(title: "التجهيز للخلوة", refresh: { await load() }) {
            if !loaded {
                EmptyCard(text: error.isEmpty ? "جارٍ الجلب…" : error)
            } else if isKhalwa {
                EmptyCard(text: "أنت من أهل الخلوة، ولا حاجة لطلب جديد.")
            } else {
                Panel(title: "طلب دخول الخلوة") {
                    Text("بارك الله فيك. هذه الصفحة للتذكير بما يُستعدّ به.\nأجب عمّا يلي بصدق وتأنٍّ، ثم أرسل طلبك إلى الشيخ، وانتظر جوابه.")
                        .font(.system(size: 13.5)).foregroundColor(p.b700)
                        .fixedSize(horizontal: false, vertical: true)
                }
                if !status.isEmpty { statusCard }
                if status == "pending" {
                    EmptyCard(text: "طلبك قيد النظر عند الإشراف — ستصلك إجابته بإذن الله.")
                } else if !open {
                    EmptyCard(text: "طلبات الخلوة متوقفة الآن.")
                } else if questions.isEmpty {
                    EmptyCard(text: "لم يضع الإشراف أسئلة التجهيز بعد.")
                } else {
                    ForEach(Array(questions.enumerated()), id: \.element.id) { i, q in
                        question(i + 1, q)
                    }
                    FormNote(text: note, ok: noteOk)
                    WideButton(label: busy ? "جارٍ الإرسال…" : "إرسال طلب الخلوة إلى الشيخ", busy: busy) {
                        Task { await send() }
                    }
                }
            }
        }
        .task { await load() }
    }

    private var statusCard: some View {
        let (label, color): (String, Color) = {
            switch status {
            case "approved": return ("مقبول", p.b600)
            case "rejected": return ("لم يُقبل بعد", p.errFg)
            default: return ("قيد النظر", p.gold600)
            }
        }()
        return VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text("طلبك الأخير").font(.system(size: 13, weight: .bold)).foregroundColor(p.b700)
                Spacer()
                Text(label).font(.system(size: 12, weight: .bold)).foregroundColor(color)
                    .padding(.horizontal, 10).padding(.vertical, 4)
                    .background(Capsule().fill(color.opacity(0.12)))
            }
            if !sentAt.isEmpty {
                Text("أُرسل في \(Clock.pretty(String(sentAt.prefix(10))))")
                    .font(.system(size: 11.5)).foregroundColor(p.b500)
            }
            if !reqNote.isEmpty {
                Text("جواب الإشراف: \(reqNote)").font(.system(size: 13)).foregroundColor(p.b800)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(14)
        .card()
    }

    private func question(_ n: Int, _ q: KhalwaQ) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("\(n). \(q.question)\(q.required ? " *" : "")")
                .font(.system(size: 14, weight: .bold)).foregroundColor(p.b800)
                .fixedSize(horizontal: false, vertical: true)
            if !q.hint.isEmpty {
                Text(q.hint).font(.system(size: 12)).foregroundColor(p.b500)
                    .fixedSize(horizontal: false, vertical: true)
            }
            if q.choice {
                ForEach(q.options, id: \.self) { o in
                    let on = answers[q.id] == o
                    Button { answers[q.id] = o } label: {
                        HStack(spacing: 8) {
                            Image(systemName: on ? "largecircle.fill.circle" : "circle")
                                .foregroundColor(on ? p.primary : p.b300)
                            Text(o).font(.system(size: 13.5)).foregroundColor(p.b800)
                            Spacer(minLength: 0)
                        }
                        .padding(.vertical, 6)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
            } else {
                TextField("اكتب جوابك هنا...", text: Binding(
                    get: { answers[q.id] ?? "" },
                    set: { answers[q.id] = $0 }
                ), axis: .vertical)
                .lineLimit(3...8)
                .font(.system(size: 14))
                .padding(10)
                .background(RoundedRectangle(cornerRadius: 12).fill(p.b50))
            }
        }
        .padding(14)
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
            note = "وصل طلبك إلى الشيخ، وسيصلك إشعار بجوابه بإذن الله."
            noteOk = true
            await load()
        } catch {
            note = Net.message(error)
            noteOk = false
        }
    }
}
