import SwiftUI

// MARK: - سماءُ بطاقة الصلاة — كـ`Scene.kt` و`Sky.kt` في أندرويد

/// طَورُ النهار بأوقات الصلاة.
enum DayPhase {
    case dawn, morning, afternoon, sunset, night

    var light: Bool { self != .morning && self != .afternoon }

    static func of(_ d: PrayerDay, _ now: Date) -> DayPhase {
        guard let fajr = d.fajr, let sunrise = d.sunrise, let dhuhr = d.dhuhr, let maghrib = d.maghrib else { return .night }
        if now < fajr { return .night }
        if now < sunrise.addingTimeInterval(1800) { return .dawn }
        if now < dhuhr { return .morning }
        if now < maghrib.addingTimeInterval(-3000) { return .afternoon }
        if now < maghrib.addingTimeInterval(1500) { return .sunset }
        return .night
    }
}

struct SkyScene: View, Equatable {
    let phase: DayPhase
    let at: Date
    var weather = "clear"
    /// أعلى جدول الأوقات — عليه يقف المسجد.
    var ground: CGFloat
    @Environment(\.palette) private var p
    @Environment(\.accessibilityReduceMotion) private var still
    @State private var born = Date()

    /// تُعاد البطاقةُ كلَّ ثانيةٍ للعدّ — والسماءُ لا تُعاد إلّا إن تغيّر طَورُها.
    static func == (a: SkyScene, b: SkyScene) -> Bool {
        a.phase == b.phase && a.weather == b.weather && a.ground == b.ground
    }

    var body: some View {
        TimelineView(.animation(minimumInterval: 1 / 12, paused: still)) { t in
            Canvas { c, size in draw(&c, size, still ? 0 : t.date.timeIntervalSince(born)) }
        }
        .accessibilityHidden(true)
    }

    // MARK: ألوان

    private func hex(_ v: UInt32, _ a: Double = 1) -> Color { Color(hex: v, alpha: a) }

    private var sky: Gradient {
        func g(_ s: [(UInt32, Double)]) -> Gradient { Gradient(stops: s.map { .init(color: hex($0.0), location: $0.1) }) }
        switch phase {
        case .dawn: return g([(0x34315F, 0), (0x6F5486, 0.42), (0xC9806F, 0.78), (0xEAA46C, 1)])
        case .morning: return g([(0x9FCDEB, 0), (0xCFE6F4, 0.52), (0xF4F1E6, 1)])
        case .afternoon: return g([(0xECCF96, 0), (0xF5E3BF, 0.5), (0xFBF4E4, 1)])
        case .sunset: return g([(0x7D3F4D, 0), (0xBD6553, 0.4), (0xE39364, 0.72), (0xF2C088, 1)])
        case .night: return g([(0x08241C, 0), (0x0F382C, 0.55), (0x185040, 1)])
        }
    }

    private var mosque: (UInt32, Double) {
        switch phase {
        case .dawn: return (0x241F45, 0.62)
        case .morning: return (0x205C49, 0.15)
        case .afternoon: return (0x205C49, 0.14)
        case .sunset: return (0x3F1C27, 0.55)
        case .night: return (0x03140E, 0.7)
        }
    }

    // MARK: الرسم

    private func draw(_ c: inout GraphicsContext, _ size: CGSize, _ t: Double) {
        let w = size.width, h = size.height
        let night = phase == .night
        c.fill(Path(CGRect(origin: .zero, size: size)),
               with: .linearGradient(sky, startPoint: .zero, endPoint: CGPoint(x: 0, y: h)))
        if (night || phase == .dawn) && weather == "clear" {
            for (i, s) in Self.stars.enumerated() where night || i < 5 {
                let tw = still ? (night ? 0.85 : 0.5) : 0.2 + 0.75 * (0.5 + 0.5 * sin((t / 3.6 + Double(i) * 0.19) * 2 * .pi))
                dot(&c, w * s.0 / 100 + s.2, h * s.1 / 100 + s.2, s.2, .white.opacity(tw * (night ? 1 : 0.6)))
            }
        }
        let dims: [String: Double] = ["storm": 0.35, "rain": 0.5, "snow": 0.5, "clouds": 0.65]
        let dim: Double = dims[weather] ?? 1
        if phase == .dawn {
            var g = c
            g.translateBy(x: w / 2, y: h - 16)
            g.scaleBy(x: w * 0.65, y: 80)
            g.fill(circle(0, 0, 1), with: .radialGradient(Gradient(stops: [
                .init(color: hex(0xFFC482, 0.55), location: 0), .init(color: hex(0xFFB478, 0), location: 0.65),
            ]), center: .zero, startRadius: 0, endRadius: 1))
        } else {
            let cy: CGFloat = (phase == .sunset ? 8 : -2) + 24
            let glow = still ? 0.75 : 0.55 + 0.35 * (0.5 + 0.5 * sin(t / 6 * 2 * .pi))
            let (inner, a): (UInt32, Double) = night ? (0xE9E2BE, 0.32) : phase == .sunset ? (0xFFD696, 0.65) : (0xFFF4D6, 0.85)
            c.fill(circle(w / 2, cy, 32), with: .radialGradient(Gradient(colors: [hex(inner, a * glow * dim), hex(inner, 0)]),
                                                                center: CGPoint(x: w / 2, y: cy), startRadius: 0, endRadius: 32))
            var b = c
            b.opacity = dim
            b.translateBy(x: w / 2, y: cy)
            b.scaleBy(x: 0.75, y: 0.75)
            if night { moon(b) } else { sun(b) }
        }
        clouds(&c, w, t)
        if weather == "rain" || weather == "storm" { rain(&c, w, h, weather == "storm") }
        if weather == "snow" { snow(&c, w, h) }
        if !phase.light && p.dark { c.fill(Path(CGRect(origin: .zero, size: size)), with: .color(.black.opacity(0.1))) }

        let (fill, o) = mosque
        let g = ground > 0 ? ground : h - 52
        c.fill(Path(CGRect(x: 0, y: g + 4, width: w, height: max(0, h - g - 4))), with: .color(hex(fill, o)))
        let s = min(min(300, w - 24) / 400, 54 / 90)
        let m = CGAffineTransform(translationX: (w - 400 * s) / 2, y: g + 4 - 90 * s).scaledBy(x: s, y: s)
        c.fill(Self.far.applying(m), with: .color(hex(fill, o * 0.55)))
        c.fill(Self.near.applying(m), with: .color(hex(fill, o)))
        if night { c.fill(Self.windows.applying(m), with: .color(hex(0xE9C77D, 0.55))) }
    }

    private func circle(_ x: CGFloat, _ y: CGFloat, _ r: CGFloat) -> Path {
        Path(ellipseIn: CGRect(x: x - r, y: y - r, width: 2 * r, height: 2 * r))
    }

    private func dot(_ c: inout GraphicsContext, _ x: CGFloat, _ y: CGFloat, _ r: CGFloat, _ color: Color) {
        c.fill(circle(x, y, r), with: .color(color))
    }

    private func sun(_ c: GraphicsContext) {
        let r: CGFloat = 11
        c.fill(circle(0, 0, r * 2.9), with: .radialGradient(Gradient(stops: [
            .init(color: hex(0xFFF4CE, 0.85), location: 0), .init(color: hex(0xFFDE93, 0.4), location: 0.26),
            .init(color: hex(0xF7C266, 0.14), location: 0.58), .init(color: hex(0xF7C266, 0), location: 1),
        ]), center: .zero, startRadius: 0, endRadius: r * 2.9))
        c.fill(circle(0, 0, r + 5), with: .color(hex(0xFFF6DC, 0.32)))
        c.fill(circle(0, 0, r), with: .radialGradient(Gradient(stops: [
            .init(color: hex(0xFFFFFF), location: 0), .init(color: hex(0xFFFDF4), location: 0.52), .init(color: hex(0xFFF0BE), location: 0.76),
            .init(color: hex(0xFFD371), location: 0.92), .init(color: hex(0xF5A93F), location: 1),
        ]), center: CGPoint(x: -r * 0.08, y: -r * 0.14), startRadius: 0, endRadius: r * 1.16))
    }

    /// القمرُ بمنزلته من الشهر.
    private func moon(_ c: GraphicsContext) {
        let r: CGFloat = 11
        let phase = Self.moonPhase(at)
        let k = cos(2 * .pi * phase)
        let lit = (1 - k) / 2
        c.fill(circle(0, 0, r * 2.7), with: .radialGradient(Gradient(colors: [hex(0xF4ECD8, 0.1 + 0.3 * lit), hex(0xF4ECD8, 0)]),
                                                            center: .zero, startRadius: 0, endRadius: r * 2.7))
        c.fill(circle(0, 0, r), with: .color(hex(0x3B5A52, 0.55)))
        /* حافّةُ الضياء نصفُ دائرةٍ، وحدُّه نصفُ بيضاويّ */
        var lp = Path()
        let side: CGFloat = phase < 0.5 ? 1 : -1
        let n = 40
        for i in 0...n {
            let a = -Double.pi / 2 + Double.pi * Double(i) / Double(n)
            let q = CGPoint(x: side * r * CGFloat(cos(a)), y: r * CGFloat(sin(a)))
            if i == 0 { lp.move(to: q) } else { lp.addLine(to: q) }
        }
        for i in 0...n {
            let a = Double.pi / 2 - Double.pi * Double(i) / Double(n)
            lp.addLine(to: CGPoint(x: side * r * CGFloat(k) * CGFloat(cos(a)), y: r * CGFloat(sin(a))))
        }
        lp.closeSubpath()
        var g = c
        g.clip(to: lp)
        g.fill(circle(0, 0, r), with: .radialGradient(Gradient(stops: [
            .init(color: hex(0xFBF6EA), location: 0), .init(color: hex(0xE9DFC8), location: 0.7), .init(color: hex(0xCFC3A6), location: 1),
        ]), center: CGPoint(x: -r * 0.16, y: -r * 0.2), startRadius: 0, endRadius: r * 1.4))
        for m in Self.maria {
            g.fill(Path(ellipseIn: CGRect(x: (m[0] - m[2]) * r, y: (m[1] - m[3]) * r, width: 2 * m[2] * r, height: 2 * m[3] * r)),
                   with: .color(hex(0xB9AD8F, 0.45)))
        }
        for m in Self.craters { g.stroke(circle(m[0] * r, m[1] * r, m[2] * r), with: .color(hex(0xB3A688, 0.55)), lineWidth: r * 0.045) }
    }

    static func moonPhase(_ d: Date) -> Double {
        let days = (d.timeIntervalSince1970 - 947_182_440) / 86400
        let x = days.truncatingRemainder(dividingBy: 29.530588853) / 29.530588853
        return x < 0 ? x + 1 : x
    }

    private func clouds(_ c: inout GraphicsContext, _ w: CGFloat, _ t: Double) {
        let list: [(CGFloat, CGFloat, CGFloat)]
        switch weather {
        case "clear": list = phase.light ? [] : [(34, 40, 34)]
        case "few": list = [(30, 40, 40), (70, 30, 28)]
        default: list = [(26, 34, 50), (74, 28, 44), (50, 6, 36)]
        }
        if list.isEmpty { return }
        let night = phase == .night, dark = weather == "rain" || weather == "storm"
        let drift = still ? 0 : -28 * CGFloat(0.5 - 0.5 * cos(t / 76 * 2 * .pi))
        let top = hex(night ? 0x8FA49C : 0xFFFFFF)
        let low = hex(night ? (dark ? 0x3A4C46 : 0x55695F) : (dark ? 0xC4D0CB : 0xE9F0ED))
        var g = c
        g.opacity = night ? 0.5 : 0.75
        for k in list {
            let u = k.2 / 34, x = w * k.0 / 100 + drift - k.2 / 2, y = k.1
            var shape = Path()
            shape.addPath(circle(x + 17 * u, y + 7 * u, 6 * u))
            shape.addPath(circle(x + 25 * u, y + 9.5 * u, 4.5 * u))
            shape.addPath(circle(x + 9 * u, y + 10 * u, 4 * u))
            shape.addRoundedRect(in: CGRect(x: x + 5 * u, y: y + 9.5 * u, width: 24 * u, height: 5 * u), cornerSize: CGSize(width: 2.5 * u, height: 2.5 * u))
            g.fill(shape, with: .linearGradient(Gradient(colors: [top, low]), startPoint: CGPoint(x: x, y: y), endPoint: CGPoint(x: x, y: y + 18 * u)))
        }
    }

    private func rain(_ c: inout GraphicsContext, _ w: CGFloat, _ h: CGFloat, _ heavy: Bool) {
        let xs: [CGFloat] = heavy ? [8, 20, 31, 42, 53, 64, 75, 86, 14, 37, 59, 81] : [12, 28, 44, 60, 76, 90]
        let ink = phase == .night ? hex(0xBFD6CE, 0.5) : hex(0x8FB2C9, 0.55)
        for (i, x) in xs.enumerated() {
            var l = Path()
            let a = CGPoint(x: w * x / 100, y: h * CGFloat(16 + (i % 3) * 14) / 100)
            l.move(to: a)
            l.addLine(to: CGPoint(x: a.x - w * 0.016, y: a.y + h * 0.12))
            c.stroke(l, with: .color(ink), style: StrokeStyle(lineWidth: 1.2, lineCap: .round))
        }
    }

    private func snow(_ c: inout GraphicsContext, _ w: CGFloat, _ h: CGFloat) {
        for (i, x) in [CGFloat(10), 24, 38, 52, 66, 80, 92, 17, 45, 73].enumerated() {
            dot(&c, w * x / 100, h * CGFloat(14 + (i % 4) * 12) / 100, i % 3 == 0 ? 1.8 : 1.3, phase == .night ? hex(0xE6F0EC, 0.75) : hex(0xFFFFFF, 0.95))
        }
    }

    private static let stars: [(CGFloat, CGFloat, CGFloat)] = [
        (8, 14, 1.4), (16, 34, 1), (24, 10, 1.2), (33, 26, 0.9), (41, 8, 1.1), (58, 18, 1), (66, 6, 1.3),
        (72, 30, 0.9), (80, 12, 1.2), (88, 24, 1), (94, 8, 0.9), (12, 46, 0.8), (50, 38, 0.8), (84, 44, 0.8),
    ]
    private static let maria: [[CGFloat]] = [[-0.32, -0.36, 0.33, 0.25], [0.09, -0.23, 0.24, 0.2], [0.32, 0.14, 0.22, 0.27], [-0.41, 0.23, 0.25, 0.2], [-0.05, 0.41, 0.16, 0.13]]
    private static let craters: [[CGFloat]] = [[0.18, 0.64, 0.1], [0.59, -0.32, 0.07], [-0.59, -0.09, 0.065]]

    private static let far = SvgPath.parse(
        "M0 78 h70 v12 H0z M18 78 q0-16 16-19 q16 3 16 19z M90 64 h6 v26 h-6z M89 64 l4-9 l4 9z "
            + "M318 78 h82 v12 h-82z M338 78 q0-15 15-18 q15 3 15 18z M380 60 h6 v30 h-6z M379 60 l4-9 l4 9z")
    private static let near = SvgPath.parse(
        "M0 84h400v6H0z M112 30 h10 v60 h-10z M108 42 h18 v4 h-18z M108 60 h18 v3 h-18z M112 30 l5-14 l5 14z "
            + "M278 30 h10 v60 h-10z M274 42 h18 v4 h-18z M274 60 h18 v3 h-18z M278 30 l5-14 l5 14z "
            + "M114.8 13 a2.2 2.2 0 1 0 4.4 0 a2.2 2.2 0 1 0 -4.4 0z M280.8 13 a2.2 2.2 0 1 0 4.4 0 a2.2 2.2 0 1 0 -4.4 0z "
            + "M132 62h136v28h-136z M166 54h68v9h-68z M168 56 Q168 22 200 14 Q232 22 232 56 Z M199 14 v-7 h2 v7z "
            + "M200 1 a4 4 0 1 0 3 6 a3 3 0 1 1 -3 -6z M138 64 Q138 48 151 45 Q164 48 164 64 Z M236 64 Q236 48 249 45 Q262 48 262 64 Z")
    private static let windows = SvgPath.parse(
        "M180 74 a5 5 0 0 1 10 0 v10 h-10z M195 74 a5 5 0 0 1 10 0 v10 h-10z M210 74 a5 5 0 0 1 10 0 v10 h-10z")
}

/// نقشُ النجوم الثمانيّة خلفيّةً خفيفة.
struct TilePattern: View {
    var cell: CGFloat = 44
    var side: CGFloat = 20
    let color: Color
    var line: CGFloat = 0.7

    var body: some View {
        Canvas { c, size in
            var path = Path()
            let q = side / 2, d = q * sqrt(2)
            var y = cell / 2
            while y - cell / 2 < size.height {
                var x = cell / 2
                while x - cell / 2 < size.width {
                    path.addRect(CGRect(x: x - q, y: y - q, width: side, height: side))
                    path.move(to: CGPoint(x: x, y: y - d))
                    path.addLine(to: CGPoint(x: x + d, y: y))
                    path.addLine(to: CGPoint(x: x, y: y + d))
                    path.addLine(to: CGPoint(x: x - d, y: y))
                    path.closeSubpath()
                    x += cell
                }
                y += cell
            }
            c.stroke(path, with: .color(color), lineWidth: line)
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

/// حلقةُ الإنجاز — تمتلئ متحرّكةً.
struct FillRing: View {
    let value: Double
    var size: CGFloat = 61
    let on: Color
    let off: Color
    var radius: CGFloat = 15.5
    var width: CGFloat = 3
    @Environment(\.accessibilityReduceMotion) private var still

    var body: some View {
        let s = size / 36
        ZStack {
            Circle().stroke(off, lineWidth: width * s)
            Circle().trim(from: 0, to: min(1, max(0, value)))
                .stroke(on, style: StrokeStyle(lineWidth: width * s, lineCap: .round))
                .rotationEffect(.degrees(-90))
                .animation(still ? nil : .timingCurve(0.22, 1, 0.36, 1, duration: 1.1), value: value)
        }
        .frame(width: radius * 2 * s, height: radius * 2 * s)
        .frame(width: size, height: size)
        .environment(\.layoutDirection, .leftToRight)
        .accessibilityHidden(true)
    }
}

/// موجةُ الصوت في بطاقة البثّ.
struct WaveBars: View {
    let on: Bool
    @Environment(\.palette) private var p
    @Environment(\.accessibilityReduceMotion) private var still
    private let bars: [Double] = [0.4, 0.75, 0.55, 1, 0.65, 0.9, 0.45, 0.8, 0.5, 0.7]

    var body: some View {
        TimelineView(.animation(minimumInterval: 1 / 20, paused: !on || still)) { t in
            Canvas { c, size in
                let s = t.date.timeIntervalSinceReferenceDate
                for (i, b) in bars.enumerated() {
                    var h = Double(size.height) * (on ? b : 0.22 + b * 0.3)
                    if on && !still { h *= 0.35 + 0.65 * (0.5 - 0.5 * cos((s / 1.1 - Double(i) * 0.1) * 2 * .pi)) }
                    let r = CGRect(x: size.width - 3 - CGFloat(i) * 6, y: (size.height - CGFloat(h)) / 2, width: 3, height: CGFloat(h))
                    c.fill(Path(roundedRect: r, cornerRadius: 1.5), with: .color(on ? p.jade : p.jade.opacity(p.dark ? 0.45 : 0.35)))
                }
            }
        }
        .frame(width: 57, height: on ? 20 : 28)
        .accessibilityHidden(true)
    }
}
