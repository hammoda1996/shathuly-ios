import SwiftUI

// MARK: - «نفحاتُ اليوم» — كـ`Nafahat.kt` في أندرويد

struct Nafha: Identifiable, Equatable {
    var id: String
    var kind: String
    var body: String
    var source: String
    var active = true

    static let kinds = [Lib.Pick(id: "quran", label: "من القرآن الكريم"), Lib.Pick(id: "hadith", label: "من الحديث الشريف"),
                        Lib.Pick(id: "hikma", label: "من الحِكَم العطائيّة"), Lib.Pick(id: "sheikh", label: "من كلام الشيخ"),
                        Lib.Pick(id: "poetry", label: "من الشعر")]

    var kindText: String { Self.kinds.first { $0.id == kind }?.label ?? "" }
    var json: JSON { ["id": id, "kind": kind, "body": body, "source": source] }

    static func one(_ o: JSON) -> Nafha {
        Nafha(id: o.str("id"), kind: o.str("kind"), body: o.isNull("body") ? "" : o.str("body"),
              source: o.isNull("source") ? "" : o.str("source"), active: o["active"] == nil || o.bool("active"))
    }

    // محفوظاتُه في هذا الجهاز
    static func saved() -> [Nafha] {
        guard let a = (try? JSONSerialization.jsonObject(with: Data(Keep.get("nafahat_saved").utf8))) as? [JSON] else { return [] }
        return a.map(one)
    }

    static func keep(_ list: [Nafha]) {
        if let d = try? JSONSerialization.data(withJSONObject: Array(list.prefix(100)).map(\.json)) {
            Keep.put("nafahat_saved", String(data: d, encoding: .utf8) ?? "")
        }
    }
}

struct NafahatCard: View {
    @EnvironmentObject private var repo: Repo
    @Environment(\.palette) private var p
    let admin: Bool
    @State private var known = false
    @State private var today: Nafha?
    @State private var all: [Nafha] = []
    @State private var saved = Nafha.saved()
    @State private var open = false
    @State private var managing = false

    var body: some View {
        Group {
            if let n = today { card(n) }
            else if admin && known {
                Button { managing = true } label: {
                    Text("نفحاتُ اليوم بلا نصوص — أضف نصّاً").font(.app(size: 13.5, weight: .bold)).foregroundColor(p.gold600)
                        .frame(maxWidth: .infinity).padding(16)
                        .overlay(RoundedRectangle(cornerRadius: 16).stroke(p.gold500.opacity(0.4), style: StrokeStyle(lineWidth: 1, dash: [5, 4])))
                        .contentShape(Rectangle())
                }
                .buttonStyle(Pressable())
            }
        }
        .task { await load() }
        .sheet(isPresented: $managing) {
            NafahatSheet(all: all) { await load() }
                .environment(\.palette, p)
                .presentationDetents([.large])
        }
    }

    private func take(_ o: JSON) {
        known = true
        today = o.obj("today").map(Nafha.one)
        all = o.arr("all").map(Nafha.one)
    }

    @discardableResult
    private func load() async -> [Nafha] {
        if Demo.on { take(Demo.nafahat()); return all }
        if !known, let d = repo.store.doc("nafahat"), let o = (try? JSONSerialization.jsonObject(with: d.0)) as? JSON { take(o) }
        if let o = try? await Net.get("/api/nafahat") {
            if let d = try? JSONSerialization.data(withJSONObject: o) { repo.store.saveDoc("nafahat", d) }
            take(o)
        }
        return all
    }

    private func card(_ n: Nafha) -> some View {
        let at = saved.contains { $0.id == n.id }
        return VStack(spacing: 0) {
            HStack(spacing: 6) {
                Glyph(Ic.star8, 18, p.gold500)
                Text("نفحاتُ اليوم · \(n.kindText)").font(.app(size: 13, weight: .bold)).foregroundColor(p.gold600).lineLimit(1).lead()
                GlyphButton(at ? Ic.saved : Ic.save, at ? "رفعُها من المحفوظات" : "حفظ النفحة", box: 40, color: p.gold600) {
                    if at { saved.removeAll { $0.id == n.id } } else { saved.insert(n, at: 0) }
                    Nafha.keep(saved)
                    Toast.show(at ? "رُفعت من محفوظاتك" : "حُفظت في هذا الجهاز")
                }
                GlyphButton(Ic.share, "مشاركة النفحة", box: 40, color: p.gold600) {
                    share("«\(n.body)»" + (n.source.isEmpty ? "" : "\n— \(n.source)"))
                }
                .padding(.trailing, -8).padding(.leading, -6)
            }
            Text(Mushaf.text(n.kind == "quran" ? "﴿\(n.body)﴾" : "«\(n.body)»", size: 19)).foregroundColor(p.b900)
                .multilineTextAlignment(.center).lineSpacing(8)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity)
            HStack(spacing: 0) {
                Text(n.source).font(.app(size: 12.5, weight: .bold)).foregroundColor(p.gold600).lead()
                if !saved.isEmpty { small("محفوظاتي (\(arNum(saved.count)))") { open.toggle() } }
                if admin { small("إدارة") { managing = true } }
            }
            if open && !saved.isEmpty {
                Hr(color: p.gold500.opacity(0.2)).padding(.top, 8)
                ForEach(saved) { o in
                    Text("\u{200F}«\(o.body)»" + (o.source.isEmpty ? "" : " — \(o.source)")).font(.app(size: 14)).foregroundColor(p.b800)
                        .lineSpacing(4).fixedSize(horizontal: false, vertical: true).lead().padding(.top, 8)
                }
            }
        }
        .padding(.horizontal, 14).padding(.top, 6).padding(.bottom, 8)
        .background(TilePattern(color: p.gold500.opacity(0.15)))
        .clipShape(RoundedRectangle(cornerRadius: 16))
        .flat(p.ivory, line: p.gold500.opacity(0.3))
    }

    private func small(_ t: String, _ tap: @escaping () -> Void) -> some View {
        Button(action: tap) {
            Text(t).font(.app(size: 12.5, weight: .bold)).foregroundColor(p.b600).padding(.horizontal, 8).padding(.vertical, 7).tapArea(5)
        }
        .buttonStyle(Pressable())
    }
}

/// إدارةُ النفحات للمشرف: إضافةٌ وتعديلٌ وإخفاءٌ وحذف.
private struct NafahatSheet: View {
    @Environment(\.palette) private var p
    @State var all: [Nafha]
    let reload: () async -> [Nafha]
    @State private var draft: Nafha?
    @State private var busy = false
    @State private var dropping: Nafha?

    init(all: [Nafha], reload: @escaping () async -> [Nafha]) {
        _all = State(initialValue: all)
        self.reload = reload
    }

    var body: some View {
        SheetBox(title: "نفحاتُ اليوم") {
            Text("نصٌّ واحدٌ يظهر للأعضاء كلَّ يوم بهذا الترتيب. اكتب النصَّ بلفظه كما في مصدره، والمصدرَ تحته. والمُخفى لا يظهر.")
                .font(.app(size: 12.5)).foregroundColor(p.b600).lineSpacing(4).padding(.bottom, 10)
            if draft != nil { form } else { list }
        }
        .confirmationDialog("حذف هذا النصّ نهائياً؟", isPresented: Binding(get: { dropping != nil }, set: { if !$0 { dropping = nil } }), titleVisibility: .visible) {
            Button("حذف", role: .destructive) { if let d = dropping { send("DELETE", d.id, [:]) } }
            Button("إلغاء", role: .cancel) {}
        }
    }

    private var bind: Binding<Nafha> { Binding(get: { draft ?? Nafha(id: "", kind: "hikma", body: "", source: "") }, set: { draft = $0 }) }

    @ViewBuilder
    private var form: some View {
        Menu {
            Picker("نوع النصّ", selection: bind.kind) { ForEach(Nafha.kinds) { Text($0.label).tag($0.id) } }
        } label: {
            HStack {
                Text(bind.wrappedValue.kindText).font(.app(size: 14.5)).foregroundColor(p.b800)
                Spacer()
                Glyph(Ic.down, 18, p.b600)
            }
            .padding(.horizontal, 14).frame(minHeight: 48).flat(radius: 12, line: p.b200)
        }
        Field(hint: "النصّ", text: bind.body, lines: 4, max: 1200).padding(.top, 10)
        Field(hint: "المصدر — مثل: سورة الرعد: ٢٨، رواه مسلم", text: bind.source, max: 160).padding(.top, 10)
        HStack(spacing: 8) {
            SolidButton(label: "حفظ", wide: true, busy: busy) {
                guard let d = draft else { return }
                let b = d.body.trimmingCharacters(in: .whitespacesAndNewlines)
                if b.count < 4 { return }
                send(d.id.isEmpty ? "POST" : "PUT", d.id, ["kind": d.kind, "body": b, "source": d.source.trimmingCharacters(in: .whitespacesAndNewlines)])
            }
            SolidButton(label: "إلغاء", main: false) { draft = nil }
        }
        .padding(.top, 12)
    }

    @ViewBuilder
    private var list: some View {
        OutlineButton(label: "+ أضف نصّاً", height: 44) { draft = Nafha(id: "", kind: "hikma", body: "", source: "") }.padding(.bottom, 6)
        ForEach(all) { x in
            VStack(alignment: .leading, spacing: 2) {
                Text(x.kindText + (x.source.isEmpty ? "" : " · \(x.source)")).font(.app(size: 11.5, weight: .bold)).foregroundColor(p.gold600)
                Text(x.body).font(.app(size: 14)).foregroundColor(p.b800).lineSpacing(4).lineLimit(3)
                HStack(spacing: 0) {
                    act("تعديل", p.primary) { draft = x }
                    act(x.active ? "إخفاء" : "إظهار", p.b600) { send("PUT", x.id, ["active": !x.active]) }
                    act("حذف", p.red) { dropping = x }
                }
            }
            .opacity(x.active ? 1 : 0.55)
            .padding(.top, 10).padding(.bottom, 6).lead()
            Hr()
        }
    }

    private func act(_ t: String, _ c: Color, _ tap: @escaping () -> Void) -> some View {
        Button(action: tap) { Text(t).font(.app(size: 12.5, weight: .bold)).foregroundColor(c).padding(.horizontal, 8).frame(height: 36).tapArea(4) }
            .buttonStyle(Pressable()).disabled(busy)
    }

    private func send(_ method: String, _ id: String, _ body: JSON) {
        busy = true
        Task {
            defer { busy = false }
            do {
                _ = try await Net.send(method, "/api/nafahat" + (id.isEmpty ? "" : "/\(id)"), body)
                draft = nil
                all = await reload()
            } catch { Toast.show(Net.message(error)) }
        }
    }
}
