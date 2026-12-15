import SwiftUI
import UIKit

/// محرّرُ «أورادي الخاصّة» — كـ`MyAwradEditor.kt`: الاسم والعدد والوحدة ويومُ
/// القراءة والملاحظة والنصّ. والحفظُ يحتاج شبكة، وما كُتب يبقى إن تعذّر.
struct WirdEditor: View {
    @EnvironmentObject private var repo: Repo
    @Environment(\.palette) private var p
    @Environment(\.dismiss) private var dismiss

    let wird: Wird?

    @State private var title = ""
    @State private var target = "1"
    @State private var unit = ""
    @State private var weekday = -1
    @State private var note = ""
    @State private var text = ""
    @State private var busy = false
    @State private var error = ""
    @State private var confirmDelete = false
    @State private var loaded = false

    /// السبتُ أوّلاً — كما في أندرويد والموقع.
    private let order = [6, 0, 1, 2, 3, 4, 5]

    var body: some View {
        NavigationView {
            Form {
                Section {
                    Text("لا يراه غيرك، ولا يدخل في نسبة الالتزام.")
                        .font(.system(size: 12))
                        .foregroundColor(p.b500)
                }
                Section(header: Text("اسم الورد")) {
                    TextField("سورة يس", text: $title)
                }
                Section {
                    HStack(spacing: 12) {
                        VStack(alignment: .leading, spacing: 4) {
                            Text("العدد").font(.system(size: 12)).foregroundColor(p.b500)
                            TextField("1", text: $target)
                                .keyboardType(.numberPad)
                        }
                        VStack(alignment: .leading, spacing: 4) {
                            Text("الوحدة").font(.system(size: 12)).foregroundColor(p.b500)
                            TextField("مرة", text: $unit)
                        }
                    }
                    Picker("يُقرأ", selection: $weekday) {
                        Text("كلَّ يوم").tag(-1)
                        ForEach(order, id: \.self) { d in
                            Text("يوماً في الأسبوع: \(Wird.days[d])").tag(d)
                        }
                    }
                }
                Section(header: Text("ملاحظة (اختياريّة)")) {
                    TextField("", text: $note)
                }
                Section(
                    header: Text("نصّ الورد (اختياريّ)"),
                    footer: Text("اكتب نصّ الورد أو الصقه هنا ليُقرأ منه — وافصل بين الفقرات بسطرٍ فارغ")
                ) {
                    TextEditor(text: $text)
                        .frame(minHeight: 140)
                }
                if !error.isEmpty {
                    Section {
                        Text(error).font(.system(size: 13)).foregroundColor(p.errFg)
                    }
                }
                if let wird {
                    Section {
                        Button(role: .destructive) {
                            if confirmDelete {
                                Task { await delete(wird) }
                            } else {
                                confirmDelete = true
                            }
                        } label: {
                            Text(confirmDelete ? "تأكيد الحذف — يُحذف الوردُ وسجلُّه" : "حذف الورد")
                                .frame(maxWidth: .infinity)
                        }
                        .disabled(busy)
                    }
                }
            }
            .navigationTitle(wird == nil ? "وردٌ خاصٌّ جديد" : "تعديل الورد")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("إلغاء") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button(busy ? "جارٍ الحفظ…" : "حفظ") { Task { await save() } }
                        .disabled(busy)
                        .font(.body.bold())
                }
            }
        }
        .onAppear(perform: load)
    }

    private func load() {
        guard !loaded else { return }
        loaded = true
        guard let w = wird else { return }
        title = w.title
        target = "\(w.target)"
        unit = w.unit
        weekday = w.weekday
        note = w.description
        text = w.body
    }

    private func save() async {
        let t = title.trimmingCharacters(in: .whitespacesAndNewlines)
        if t.count < 2 {
            error = "اكتب اسم الورد (حرفان على الأقلّ)"
            return
        }
        busy = true
        error = ""
        let day: Any
        if (0...6).contains(weekday) { day = weekday } else { day = NSNull() }
        let body: JSON = [
            "title": t,
            "target_count": Int(target.trimmingCharacters(in: .whitespaces)) ?? 1,
            "unit": unit.trimmingCharacters(in: .whitespacesAndNewlines),
            "weekday": day,
            "description": note.trimmingCharacters(in: .whitespacesAndNewlines),
            "body": text.trimmingCharacters(in: .whitespacesAndNewlines),
        ]
        let err = await repo.saveMine(id: wird?.id, body: body)
        busy = false
        if let err {
            error = err
        } else {
            dismiss()
        }
    }

    private func delete(_ w: Wird) async {
        busy = true
        error = ""
        let err = await repo.deleteMine(id: w.id)
        busy = false
        if let err {
            error = err
            confirmDelete = false
        } else {
            dismiss()
        }
    }
}

/// نصُّ الورد الخاصّ بملء الشاشة — وفي أسفله زرُّ تعليمه ما دام اليومُ قد أتى.
struct WirdReader: View {
    @EnvironmentObject private var repo: Repo
    @Environment(\.palette) private var p
    @Environment(\.dismiss) private var dismiss
    @AppStorage("reader.size") private var size: Double = 21

    let wird: Wird
    let date: String
    let canMark: Bool

    var body: some View {
        let done = repo.isDone(wird, on: date)
        VStack(spacing: 0) {
            HStack {
                Button { dismiss() } label: {
                    Image(systemName: "xmark")
                        .font(.system(size: 16, weight: .semibold))
                        .foregroundColor(p.b600)
                        .frame(width: 40, height: 40)
                }
                VStack(alignment: .leading, spacing: 1) {
                    Text(wird.title)
                        .font(.system(size: 16, weight: .bold))
                        .foregroundColor(p.b800)
                        .lineLimit(1)
                    let sub = [wird.target > 0 ? wird.amount : "", wird.description].filter { !$0.isEmpty }.joined(separator: " · ")
                    if !sub.isEmpty {
                        Text(sub).font(.system(size: 11)).foregroundColor(p.b500).lineLimit(1)
                    }
                }
                Spacer()
                Button { size = max(15, size - 2) } label: {
                    Text("أ−").font(.system(size: 14, weight: .bold)).foregroundColor(p.b600).frame(width: 36, height: 36)
                }
                Button { size = min(40, size + 2) } label: {
                    Text("أ+").font(.system(size: 18, weight: .bold)).foregroundColor(p.b600).frame(width: 36, height: 36)
                }
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 6)
            .background(p.surface)

            ScrollView {
                Text(wird.body)
                    .font(.system(size: size))
                    .foregroundColor(p.b800)
                    .lineSpacing(size * 0.6)
                    .multilineTextAlignment(.leading)
                    .frame(maxWidth: 680, alignment: .leading)
                    .frame(maxWidth: .infinity)
                    .padding(.horizontal, 20)
                    .padding(.vertical, 24)
            }
            .background(p.bg)

            if canMark {
                Button {
                    UIImpactFeedbackGenerator(style: .light).impactOccurred()
                    repo.toggle(wird, date: date, done: !done)
                } label: {
                    Text(done ? "✓ علّمتَه مقروءاً — اضغط للتراجع" : "قرأتُه — علّمه")
                        .font(.system(size: 15, weight: .bold))
                        .foregroundColor(done ? p.b700 : .white)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 13)
                        .background(RoundedRectangle(cornerRadius: 12).fill(done ? p.b50 : p.primary))
                }
                .buttonStyle(Pressable())
                .padding(.horizontal, 16)
                .padding(.vertical, 10)
                .background(p.surface)
            }
        }
    }
}
