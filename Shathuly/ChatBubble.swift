import SwiftUI
import UIKit

/// نصُّ الخادم للصورة بلا تعليق.
let imageText = "🖼️ صورة"

/// ما يُرسم في الفقاعة — يُحسب مرّةً في القائمة.
struct BubbleData: Equatable {
    let m: ChatMsg
    var album: [ChatMsg] = []
    let mine: Bool
    let room: Bool
    let name: String
    let face: String
    let first: Bool
    let last: Bool
    let status: String
    let quoteName: String
    let quoteText: String
}

/// زوايا الفقاعة: الزاويةُ العليا من جهة صاحبها أصغرُ في أوّل رسائله المتتابعة.
private struct BubbleShape: Shape {
    let mine: Bool
    let first: Bool

    func path(in r: CGRect) -> Path {
        let big: CGFloat = min(16, r.height / 2), small: CGFloat = first ? min(6, big) : big
        let tl = mine ? small : big, tr = mine ? big : small
        var p = Path()
        p.move(to: CGPoint(x: r.minX + tl, y: r.minY))
        p.addLine(to: CGPoint(x: r.maxX - tr, y: r.minY))
        p.addArc(center: CGPoint(x: r.maxX - tr, y: r.minY + tr), radius: tr, startAngle: .degrees(-90), endAngle: .degrees(0), clockwise: false)
        p.addLine(to: CGPoint(x: r.maxX, y: r.maxY - big))
        p.addArc(center: CGPoint(x: r.maxX - big, y: r.maxY - big), radius: big, startAngle: .degrees(0), endAngle: .degrees(90), clockwise: false)
        p.addLine(to: CGPoint(x: r.minX + big, y: r.maxY))
        p.addArc(center: CGPoint(x: r.minX + big, y: r.maxY - big), radius: big, startAngle: .degrees(90), endAngle: .degrees(180), clockwise: false)
        p.addLine(to: CGPoint(x: r.minX, y: r.minY + tl))
        p.addArc(center: CGPoint(x: r.minX + tl, y: r.minY + tl), radius: tl, startAngle: .degrees(180), endAngle: .degrees(270), clockwise: false)
        p.closeSubpath()
        return p
    }
}

struct BubbleActs {
    let menu: (ChatMsg) -> Void
    let reply: (ChatMsg) -> Void
    let jump: (String) -> Void
    let image: (String) -> Void
    let react: (ChatMsg, String) -> Void
    let profile: (String) -> Void
    let file: (ChatMsg, Bool) -> Void
}

/// فقاعةُ رسالة — كـ`ChatBubble.kt`. والصفُّ مرسومٌ من اليسار إلى اليمين عمداً: رسائلي في اليسار
/// ورسائلُ غيري في اليمين، والسحبُ إلى اليسار ردٌّ — وما في داخلها عربيُّ الاتّجاه.
struct Bubble: View {
    @Environment(\.palette) private var p
    let d: BubbleData
    let me: String
    let max: CGFloat
    let flash: Bool
    let names: NSRegularExpression?
    let myName: String
    let act: BubbleActs
    @State private var pull: CGFloat = 0

    private var m: ChatMsg { d.m }
    private var reacted: Bool { !m.reactions.isEmpty && !m.deleted }
    private var caption: String { m.isImage && !m.content.isEmpty && m.content != imageText ? m.content : "" }
    private var media: Bool { m.isImage && caption.isEmpty }
    private var live: Bool { !m.deleted && !m.pending }
    private var ink: Color { d.mine ? p.b900 : p.b800 }

    var body: some View {
        HStack(alignment: .bottom, spacing: 6) {
            if !d.mine { Spacer(minLength: 0) }
            content
                .padding(.bottom, reacted ? 8 : 0)
                .environment(\.layoutDirection, .rightToLeft)
                .background(BubbleShape(mine: d.mine, first: d.first).fill(d.mine ? p.b100 : p.surface))
                .clipShape(BubbleShape(mine: d.mine, first: d.first))
                .overlay(BubbleShape(mine: d.mine, first: d.first)
                    .stroke(flash ? p.gold500.opacity(0.7) : d.mine ? .clear : p.sand200.opacity(0.7), lineWidth: flash ? 2 : 1))
                .contentShape(Rectangle())
                .onTapGesture {}
                .onLongPressGesture(minimumDuration: 0.35) {
                    guard live else { return }
                    UIImpactFeedbackGenerator(style: .medium).impactOccurred()
                    act.menu(m)
                }
                .padding(.bottom, reacted ? 14 : 0)
                .overlay(alignment: d.mine ? .bottomLeading : .bottomTrailing) { if reacted { chips.padding(.horizontal, 8) } }
                .frame(maxWidth: max, alignment: d.mine ? .leading : .trailing)
                .fixedSize(horizontal: false, vertical: true)
                .offset(x: pull)
                .simultaneousGesture(drag)
                .accessibilityElement(children: .contain)
                .accessibilityLabel("رسالة من \(d.mine ? "أنت" : d.name)")
                .accessibilityAction(named: "أدوات الرسالة") { if live { act.menu(m) } }
                .accessibilityAction(named: "ردّ") { if live { act.reply(m) } }
            if d.room && !d.mine {
                Group {
                    if d.last {
                        Button { act.profile(m.senderId) } label: { Face(name: d.name, url: d.face, size: 32) }
                            .buttonStyle(Pressable()).accessibilityLabel("صفحة \(d.name)")
                    } else { Color.clear.frame(height: 1) }
                }
                .frame(width: 32).padding(.bottom, reacted ? 14 : 0)
            }
            if d.mine { Spacer(minLength: 0) }
        }
        .overlay(alignment: d.mine ? .leading : .trailing) {
            if pull < 0 {
                Glyph(Ci.reply, 16, p.b700).padding(8).background(Circle().fill(p.surface)).overlay(Circle().stroke(p.panelLine))
                    .opacity(min(1, -pull / 56)).padding(.horizontal, 4)
            }
        }
        .environment(\.layoutDirection, .leftToRight)
    }

    private var drag: some Gesture {
        DragGesture(minimumDistance: 24).onChanged { x in
            guard live, m.kind != "voice", abs(x.translation.width) > abs(x.translation.height) else { return }
            let now = Swift.max(-72, min(0, x.translation.width))
            if now <= -56 && pull > -56 { UISelectionFeedbackGenerator().selectionChanged() }
            pull = now
        }
        .onEnded { _ in
            let go = pull <= -56
            withAnimation(.easeOut(duration: 0.15)) { pull = 0 }
            if go { act.reply(m) }
        }
    }

    // MARK: ما في داخلها

    private var content: some View {
        VStack(alignment: .leading, spacing: 0) {
            if d.room && !d.mine && d.first && !media {
                Button { act.profile(m.senderId) } label: {
                    Text(d.name).font(.app(size: 12.5, weight: .bold)).foregroundColor(p.dark ? p.b600 : p.primary).lineLimit(1)
                }
                .buttonStyle(Pressable()).padding(.bottom, 2)
            }
            if m.forwarded && !m.deleted {
                HStack(spacing: 4) {
                    Glyph(Ci.forward, 14, p.b600)
                    Text("محوَّلة").font(.app(size: 11.5)).foregroundColor(p.b600)
                }
                .padding(.bottom, 2).padding(.leading, media ? 10 : 0).padding(.top, media ? 6 : 0)
            }
            if !m.replyTo.isEmpty && !m.deleted { quote.padding(.bottom, 4).padding(media ? 4 : 0) }
            if m.deleted {
                words("حُذفت هذه الرسالة", 14, p.b500)
            } else if m.isVoice {
                VoiceNote(src: m.audioUrl, ms: m.audioMs, mine: d.mine, seed: m.id).frame(width: 248)
                foot(metaInk).frame(width: 248, alignment: .trailing)
            } else if m.isFile {
                fileCard.frame(width: 248)
                foot(metaInk).frame(width: 248, alignment: .trailing).padding(.top, 2)
            } else if m.isImage {
                pictures
                if !caption.isEmpty { words(caption, 15, ink).padding(.top, 4) }
            } else {
                words(m.content, 15, ink)
            }
        }
        .padding(.horizontal, media ? 0 : 10).padding(.vertical, media ? 0 : 6)
        .overlay(alignment: .bottomTrailing) {
            if media {
                foot(.white).padding(.horizontal, 6).padding(.vertical, 2).background(Capsule().fill(.black.opacity(0.45))).padding(8)
            } else if !m.isVoice && !m.isFile {
                foot(metaInk).padding(.horizontal, 10).padding(.bottom, 6)
            }
        }
    }

    private var metaInk: Color { d.mine ? p.b700.opacity(p.dark ? 0.8 : 0.7) : p.b500 }

    private var stamp: String {
        guard let at = m.date else { return "" }
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "HH:mm"
        return f.string(from: at)
    }

    private func foot(_ color: Color) -> some View {
        HStack(spacing: 4) {
            if m.edited && !m.deleted { Text("معدّلة") }
            Text(stamp)
            if d.mine && !m.deleted && !d.status.isEmpty {
                Glyph(d.status == "wait" ? Ic.clock : d.status == "sent" ? Ic.check : Ci.checks, 14,
                      d.status == "read" ? (p.dark ? p.live : emerald) : color)
                    .accessibilityElement()
                    .accessibilityLabel(["read": "قُرئت", "delivered": "وصلت", "sent": "أُرسلت"][d.status] ?? "تُرسل")
            }
        }
        .font(.app(size: 10.5)).foregroundColor(color)
    }

    /// النصُّ، وفي آخره فراغٌ خفيٌّ بقدر الوقت والعلامة فلا يقعان عليه.
    private func words(_ t: String, _ size: CGFloat, _ color: Color) -> some View {
        let gap = (m.edited && !m.deleted ? "معدّلة\u{A0}" : "") + stamp + (d.mine && !m.deleted && !d.status.isEmpty ? "\u{A0}\u{A0}\u{A0}\u{A0}\u{A0}\u{A0}" : "\u{A0}")
        return (Text(marked(t)).font(.app(size: size)).foregroundColor(color) + Text(" \u{A0}" + gap).font(.app(size: 10.5)).foregroundColor(.clear))
            .lineSpacing(size * 0.3)
            .multilineTextAlignment(.leading)
            .fixedSize(horizontal: false, vertical: true)
            .accessibilityLabel(t)
    }

    /// «@الاسم» ملوّناً — واسمي أنا على ذهبيّ.
    private func marked(_ t: String) -> AttributedString {
        var out = AttributedString(t)
        guard t.contains("@"), let names else { return out }
        for r in names.matches(in: t, range: NSRange(t.startIndex..., in: t)) {
            guard let s = Range(r.range(at: 2), in: t), let a = Range(s, in: out) else { continue }
            let mineName = !myName.isEmpty && t[s] == "@" + myName
            out[a].font = .app(size: 15, weight: .bold)
            out[a].foregroundColor = mineName ? p.gold600 : p.dark ? p.b600 : p.primary
            if mineName { out[a].backgroundColor = p.gold500.opacity(0.2) }
        }
        return out
    }

    private var quote: some View {
        Button { act.jump(m.replyTo) } label: {
            HStack(spacing: 0) {
                Rectangle().fill(p.primary).frame(width: 3)
                VStack(alignment: .leading, spacing: 0) {
                    Text(d.quoteName).font(.app(size: 12, weight: .bold)).foregroundColor(p.dark ? p.b600 : p.primary).lineLimit(1)
                    Text(d.quoteText).font(.app(size: 12.5)).foregroundColor(p.b700).lineLimit(2).multilineTextAlignment(.leading)
                }
                .padding(.horizontal, 8).padding(.vertical, 4)
            }
            .fixedSize(horizontal: false, vertical: true)
            .background(d.mine ? p.surface.opacity(0.6) : p.b50)
            .clipShape(RoundedRectangle(cornerRadius: 8))
        }
        .buttonStyle(Pressable())
    }

    private var fileCard: some View {
        HStack(spacing: 10) {
            Glyph(Ci.file, 20, p.red).frame(width: 40, height: 44).background(RoundedRectangle(cornerRadius: 8).fill(p.red.opacity(0.1)))
            VStack(alignment: .leading, spacing: 2) {
                Text(m.fileName.isEmpty ? "ملف" : m.fileName).font(.app(size: 13.5, weight: .bold)).foregroundColor(p.b800).lineLimit(2).multilineTextAlignment(.leading)
                Text("\u{200F}PDF · \(Self.size(m.fileSize))").font(.app(size: 11)).foregroundColor(p.b600)
            }
            .lead()
            GlyphButton(Ci.download, "تنزيل الملف", size: 20, box: 40) { act.file(m, true) }
        }
        .padding(8)
        .background(RoundedRectangle(cornerRadius: 12).fill(p.dark ? Color.black.opacity(0.1) : p.sand50.opacity(0.8)))
        .contentShape(Rectangle())
        .onTapGesture { act.file(m, false) }
    }

    static func size(_ b: Int) -> String {
        if b < 1024 * 1024 { return "\(arNum(Swift.max(1, Int((Double(b) / 1024).rounded())))) ك.ب" }
        let f = NumberFormatter()
        f.locale = Locale(identifier: "ar_EG@numbers=arab")
        f.maximumFractionDigits = 1
        return (f.string(from: NSNumber(value: Double(b) / 1_048_576)) ?? "") + " م.ب"
    }

    // MARK: الصور

    private var picWidth: CGFloat { min(d.room && !d.mine ? 240 : 264, max - (media ? 0 : 20)) }

    @ViewBuilder
    private var pictures: some View {
        let a = d.album
        let w = picWidth, cell = (w - 2) / 2
        if a.count < 2 {
            Button { act.image(m.imageUrl) } label: {
                AsyncImage(url: absURL(m.imageUrl)) { $0.resizable().scaledToFill() } placeholder: { p.sand100.frame(height: 200) }
                    .frame(width: w).frame(minHeight: 128, maxHeight: 320).clipped()
                    .clipShape(RoundedRectangle(cornerRadius: caption.isEmpty ? 0 : 12))
                    .contentShape(Rectangle())
            }
            .buttonStyle(Pressable()).accessibilityLabel("صورة")
        } else {
            VStack(spacing: 2) {
                if a.count == 3 {
                    pic(a[0], w, cell)
                    HStack(spacing: 2) { pic(a[1], cell, cell); pic(a[2], cell, cell) }
                } else {
                    HStack(spacing: 2) { pic(a[0], cell, cell); pic(a[1], cell, cell) }
                    if a.count > 3 { HStack(spacing: 2) { pic(a[2], cell, cell); pic(a[3], cell, cell, more: a.count - 4) } }
                }
            }
        }
    }

    private func pic(_ x: ChatMsg, _ w: CGFloat, _ h: CGFloat, more: Int = 0) -> some View {
        Button { act.image(x.imageUrl) } label: {
            AsyncImage(url: absURL(x.imageUrl)) { $0.resizable().scaledToFill() } placeholder: { p.sand100 }
                .frame(width: w, height: h).clipped()
                .overlay {
                    if more > 0 {
                        Color.black.opacity(0.45).overlay(Text("+\(arNum(more))").font(.app(size: 20, weight: .bold)).foregroundColor(.white))
                    }
                }
                .contentShape(Rectangle())
        }
        .buttonStyle(Pressable()).accessibilityLabel("صورة")
    }

    // MARK: التفاعلات

    private var chips: some View {
        let mineE = m.reactions.first { $0.u == me }?.e
        var kinds: [String] = []
        for r in m.reactions where !kinds.contains(r.e) { kinds.append(r.e) }
        return HStack(spacing: 2) {
            ForEach(kinds, id: \.self) { e in
                let n = m.reactions.filter { $0.e == e }.count, on = e == mineE
                Button { act.react(m, on ? "" : e) } label: {
                    HStack(spacing: 2) {
                        Text(e).font(.app(size: 12))
                        if n > 1 { Text(arNum(n)).font(.app(size: 10.5, weight: .bold)).foregroundColor(p.b700) }
                    }
                    .padding(.horizontal, 6).frame(height: 24)
                    .background(Capsule().fill(on ? p.b50 : p.surface)).overlay(Capsule().stroke(on ? p.b300 : p.sand200))
                    .tapArea(8)
                }
                .buttonStyle(Pressable()).accessibilityLabel("\(e) \(arNum(n))")
            }
        }
    }
}
