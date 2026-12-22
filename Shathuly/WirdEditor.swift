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
    @State private var unit = "مرة"
    @State private var days: [Int] = []
    @State private var at = ""
    @State private var remind = false
    @State private var choosing = false
    @State private var clock = Date()
    @State private var note = ""
    @State private var text = ""
    @State private var busy = false
    @State private var error = ""
    @State private var confirmDelete = false
    @State private var loaded = false

    var body: some View {
        SheetBox(title: wird == nil ? "وردٌ خاصٌّ جديد" : "تعديل الورد", foot: AnyView(foot)) {
            Group {
                Text("لا يراه غيرك، ولا يدخل في نسبة الالتزام.").font(.app(size: 12.5)).foregroundColor(p.b600)
                label("اسم الورد")
                Field(hint: "سورة يس", text: $title, max: 120)
                HStack(spacing: 10) {
                    VStack(alignment: .leading, spacing: 0) {
                        label("العدد")
                        Field(hint: "1", text: $target).keyboardType(.numberPad)
                    }
                    VStack(alignment: .leading, spacing: 0) {
                        label("الوحدة")
                        Field(hint: "مرة", text: $unit, max: 40)
                    }
                }
                label("أيّامه")
                Flow(spacing: 6, lineSpacing: 6) {
                    day("كلَّ يوم", days.isEmpty, solid: true) { days = [] }
                    ForEach(WirdLogic.week, id: \.self) { n in
                        day(WirdLogic.short(n), days.contains(n), solid: false) {
                            if let i = days.firstIndex(of: n) { days.remove(at: i) } else { days.append(n) }
                        }
                    }
                }
            }
            Group {
                label("وقته (اختياريّ)")
                when
                label("ملاحظة (اختياريّة)")
                Field(hint: "", text: $note, max: 500)
                label("نصّ الورد (اختياريّ)")
                TextField("اكتب نصّ الورد أو الصقه هنا ليُقرأ منه — وافصل بين الفقرات بسطرٍ فارغ", text: $text, axis: .vertical)
                    .lineLimit(6...14)
                    .font(.app(size: 15)).foregroundColor(p.b800)
                    .padding(14)
                    .flat(radius: 12, line: p.b200)
                    .onChange(of: text) { if $0.count > 20000 { text = String($0.prefix(20000)) } }
                if let wird {
                    Button {
                        if confirmDelete { Task { await delete(wird) } } else { confirmDelete = true }
                    } label: {
                        Text(confirmDelete ? "تأكيد الحذف — يُحذف الوردُ وسجلُّه" : "حذف الورد")
                            .font(.app(size: 13.5, weight: .bold)).foregroundColor(p.errFg)
                            .frame(maxWidth: .infinity, minHeight: 44)
                            .background(RoundedRectangle(cornerRadius: 12).fill(confirmDelete ? p.errBg : .clear))
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(Pressable())
                    .disabled(busy)
                    .padding(.top, 14)
                }
            }
        }
        .onAppear(perform: load)
    }

    private var foot: some View {
        VStack(spacing: 8) {
            if !error.isEmpty { Notice(text: error, bg: p.errBg, fg: p.errFg) }
            HStack(spacing: 8) {
                SolidButton(label: busy ? "جارٍ الحفظ…" : "حفظ", height: 48, wide: true, busy: busy) { Task { await save() } }
                SolidButton(label: "إلغاء", main: false, height: 48) { dismiss() }
            }
        }
    }

    private func label(_ t: String) -> some View {
        Text(t).font(.app(size: 12.5, weight: .bold)).foregroundColor(p.b700).padding(.top, 14).padding(.bottom, 6).lead()
    }

    private func day(_ t: String, _ on: Bool, solid: Bool, _ tap: @escaping () -> Void) -> some View {
        Button(action: tap) {
            Text(t).font(.app(size: 13, weight: .bold)).foregroundColor(on && solid ? p.onPrimary : on ? p.b800 : p.b700)
                .padding(.horizontal, 11).frame(minHeight: 38)
                .flat(on && solid ? p.primary : on ? p.b100 : .clear, radius: 8, line: on ? p.primary : p.sand200)
                .tapArea(3)
        }
        .buttonStyle(Pressable())
        .accessibilityAddTraits(on ? .isSelected : [])
    }

    @ViewBuilder
    private var when: some View {
        let can = !at.isEmpty, on = can && remind
        HStack(spacing: 10) {
            HStack(spacing: 0) {
                Button { withAnimation { choosing.toggle() }; if choosing && at.isEmpty { at = Self.hm(clock) } } label: {
                    Text(at.isEmpty ? "بلا وقت" : WirdLogic.clock12(at)).font(.app(size: 14.5)).foregroundColor(at.isEmpty ? p.b500 : p.b800)
                        .padding(.leading, 14).lead().frame(minHeight: 46).contentShape(Rectangle())
                }
                .buttonStyle(Pressable())
                if can { GlyphButton(Ic.close, "بلا وقت", size: 14, box: 38, color: p.b500) { at = ""; remind = false; choosing = false } }
            }
            .flat(radius: 12, line: p.b200)
            Button { if can { remind.toggle() } else { Toast.show("اختر وقته أوّلاً") } } label: {
                HStack(spacing: 6) {
                    Glyph(on ? Ic.check : Ic.bell, 17, on ? p.jade : p.b700)
                    Text("ذكّرني في وقته").font(.app(size: 13, weight: .bold)).foregroundColor(p.b800).lineLimit(1).minimumScaleFactor(0.8)
                }
                .padding(.horizontal, 10).lead().frame(minHeight: 46)
                .flat(on ? p.mint : .clear, radius: 12, line: on ? p.primary : p.sand200)
            }
            .buttonStyle(Pressable())
            .opacity(can ? 1 : 0.55)
            .accessibilityAddTraits(on ? .isSelected : [])
        }
        if choosing {
            DatePicker("", selection: $clock, displayedComponents: .hourAndMinute)
                .datePickerStyle(.wheel).labelsHidden().frame(maxWidth: .infinity)
                .environment(\.locale, Locale(identifier: "ar@numbers=latn"))
                .onChange(of: clock) { at = Self.hm($0) }
        }
    }

    private static func hm(_ d: Date) -> String {
        let c = Calendar.current.dateComponents([.hour, .minute], from: d)
        return String(format: "%02d:%02d", locale: Locale(identifier: "en_US_POSIX"), c.hour ?? 0, c.minute ?? 0)
    }

    private func load() {
        guard !loaded else { return }
        loaded = true
        clock = Calendar.current.date(bySettingHour: 6, minute: 0, second: 0, of: Date()) ?? Date()
        guard let w = wird else { return }
        title = w.title
        target = "\(w.target)"
        unit = w.unit
        days = WirdLogic.daysOf(w)
        at = w.atTime
        remind = w.remind
        let hm = at.split(separator: ":").compactMap { Int($0) }
        if hm.count == 2 { clock = Calendar.current.date(bySettingHour: hm[0], minute: hm[1], second: 0, of: Date()) ?? clock }
        note = w.description
        text = w.body
    }

    private func save() async {
        let t = title.split(whereSeparator: \.isWhitespace).joined(separator: " ")
        if t.count < 2 {
            error = "اكتب اسم الورد (حرفان على الأقلّ)"
            return
        }
        busy = true
        error = ""
        let body: JSON = [
            "title": t,
            "target_count": Int(target.trimmingCharacters(in: .whitespaces)) ?? 1,
            "unit": unit.trimmingCharacters(in: .whitespacesAndNewlines),
            "days": days,
            "at_time": at,
            "remind": remind && !at.isEmpty,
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
                        .font(.app(size: 16, weight: .semibold))
                        .foregroundColor(p.b600)
                        .frame(width: 40, height: 40)
                }
                VStack(alignment: .leading, spacing: 1) {
                    Text(wird.title)
                        .font(.app(size: 16, weight: .bold))
                        .foregroundColor(p.b800)
                        .lineLimit(1)
                    let sub = [wird.target > 0 ? wird.amount : "", wird.description].filter { !$0.isEmpty }.joined(separator: " · ")
                    if !sub.isEmpty {
                        Text(sub).font(.app(size: 11)).foregroundColor(p.b500).lineLimit(1)
                    }
                }
                Spacer()
                Button { size = max(15, size - 2) } label: {
                    Text("أ−").font(.app(size: 14, weight: .bold)).foregroundColor(p.b600).frame(width: 36, height: 36)
                }
                Button { size = min(40, size + 2) } label: {
                    Text("أ+").font(.app(size: 18, weight: .bold)).foregroundColor(p.b600).frame(width: 36, height: 36)
                }
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 6)
            .background(p.surface)

            ScrollView {
                Text(wird.body)
                    .font(.app(size: size))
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
                        .font(.app(size: 15, weight: .bold))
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
