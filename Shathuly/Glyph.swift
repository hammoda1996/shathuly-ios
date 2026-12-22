import SwiftUI

// MARK: - أيقوناتُ الموقع برسمها نفسِه — كـ`Glyph.kt` في أندرويد

/// أيقونةٌ من مسار SVG — خطٌّ أو ملء، على شبكةٍ مربّعة.
final class Mark {
    let fill: Bool
    let stroke: CGFloat
    let box: CGFloat
    private let d: String
    /// يُقرأ المسارُ مرّةً عند أوّل رسم.
    private(set) lazy var path: Path = SvgPath.parse(d)

    init(_ d: String, fill: Bool = false, stroke: CGFloat = 1.8, box: CGFloat = 24) {
        self.d = d
        self.fill = fill
        self.stroke = stroke
        self.box = box
    }
}

private struct MarkShape: Shape {
    let mark: Mark

    func path(in rect: CGRect) -> Path {
        let s = min(rect.width, rect.height) / mark.box
        let t = CGAffineTransform(translationX: rect.midX - mark.box * s / 2, y: rect.midY - mark.box * s / 2)
            .scaledBy(x: s, y: s)
        return mark.path.applying(t)
    }

    /// الأيقوناتُ لا تنقلب في العربيّة — رُسمت لاتّجاهها.
    @available(iOS 17.0, *)
    var layoutDirectionBehavior: LayoutDirectionBehavior { .fixed }
}

struct Glyph: View {
    let mark: Mark
    var size: CGFloat = 20
    var color: Color? = nil
    @Environment(\.palette) private var p

    init(_ mark: Mark, _ size: CGFloat = 20, _ color: Color? = nil) {
        self.mark = mark
        self.size = size
        self.color = color
    }

    var body: some View {
        Group {
            if mark.fill {
                MarkShape(mark: mark).fill(color ?? p.b700)
            } else {
                MarkShape(mark: mark)
                    .stroke(color ?? p.b700,
                            style: StrokeStyle(lineWidth: mark.stroke * size / mark.box, lineCap: .round, lineJoin: .round))
            }
        }
        .frame(width: size, height: size)
        .accessibilityHidden(true)
    }
}

/// قارئُ مسارات SVG بأوامرها التي في أيقوناتنا: M L H V C S Q A Z بصغيرها وكبيرها.
enum SvgPath {
    static func parse(_ d: String) -> Path {
        var path = Path()
        let s = Array(d.utf8)
        var i = 0
        var cmd: UInt8 = 0
        var x: CGFloat = 0, y: CGFloat = 0
        var sx: CGFloat = 0, sy: CGFloat = 0
        /// نقطةُ التحكّم الأخيرة — لأمر S.
        var cx: CGFloat = 0, cy: CGFloat = 0
        var smooth = false

        func skip() {
            while i < s.count, s[i] == 32 || s[i] == 44 || s[i] == 10 || s[i] == 9 { i += 1 }
        }
        func number() -> CGFloat {
            skip()
            let a = i
            if i < s.count, s[i] == 45 || s[i] == 43 { i += 1 }
            var dot = false
            while i < s.count {
                if s[i] >= 48 && s[i] <= 57 { i += 1 } else if s[i] == 46 && !dot { dot = true; i += 1 } else { break }
            }
            guard i > a, let t = String(bytes: s[a..<i], encoding: .ascii), let v = Double(t) else {
                i = max(i, a + 1)
                return 0
            }
            return CGFloat(v)
        }
        /// رايتا القوس رقمٌ واحدٌ لكلٍّ وقد يلتصقان بما بعدهما.
        func flag() -> Bool {
            skip()
            guard i < s.count else { return false }
            let on = s[i] == 49
            i += 1
            return on
        }

        while true {
            skip()
            guard i < s.count else { break }
            let ch = s[i]
            let letter = (ch >= 65 && ch <= 90) || (ch >= 97 && ch <= 122)
            if letter {
                cmd = ch
                i += 1
            } else if cmd == 0 {
                break
            }
            let rel = cmd >= 97
            let up = rel ? cmd - 32 : cmd
            let ox = rel ? x : 0, oy = rel ? y : 0
            var kept = false
            switch up {
            case 77: // M
                x = ox + number()
                y = oy + number()
                sx = x
                sy = y
                path.move(to: CGPoint(x: x, y: y))
                cmd = rel ? 108 : 76
            case 76: // L
                x = ox + number()
                y = oy + number()
                path.addLine(to: CGPoint(x: x, y: y))
            case 72: // H
                x = ox + number()
                path.addLine(to: CGPoint(x: x, y: y))
            case 86: // V
                y = oy + number()
                path.addLine(to: CGPoint(x: x, y: y))
            case 67, 83: // C S
                var c1 = CGPoint(x: x, y: y)
                if up == 67 {
                    let a = ox + number(), b = oy + number()
                    c1 = CGPoint(x: a, y: b)
                } else if smooth {
                    c1 = CGPoint(x: 2 * x - cx, y: 2 * y - cy)
                }
                cx = ox + number()
                cy = oy + number()
                x = ox + number()
                y = oy + number()
                path.addCurve(to: CGPoint(x: x, y: y), control1: c1, control2: CGPoint(x: cx, y: cy))
                kept = true
            case 81: // Q
                let a = ox + number(), b = oy + number()
                x = ox + number()
                y = oy + number()
                path.addQuadCurve(to: CGPoint(x: x, y: y), control: CGPoint(x: a, y: b))
            case 65: // A
                let rx = number(), ry = number(), turn = number()
                let large = flag(), sweep = flag()
                let tx = ox + number(), ty = oy + number()
                arc(&path, from: CGPoint(x: x, y: y), to: CGPoint(x: tx, y: ty), rx: rx, ry: ry, turn: turn, large: large, sweep: sweep)
                x = tx
                y = ty
            case 90: // Z
                path.closeSubpath()
                x = sx
                y = sy
                cmd = 0
            default:
                i += 1
            }
            smooth = kept
        }
        return path
    }

    /// قوسُ SVG منحنياتٍ — بالطريقة المعروفة في مواصفته.
    private static func arc(_ path: inout Path, from a: CGPoint, to b: CGPoint, rx: CGFloat, ry: CGFloat,
                            turn: CGFloat, large: Bool, sweep: Bool) {
        var rx = abs(rx), ry = abs(ry)
        if rx == 0 || ry == 0 || a == b { path.addLine(to: b); return }
        let phi = turn * .pi / 180
        let cosp = cos(phi), sinp = sin(phi)
        let dx = (a.x - b.x) / 2, dy = (a.y - b.y) / 2
        let x1 = cosp * dx + sinp * dy, y1 = -sinp * dx + cosp * dy
        let over = x1 * x1 / (rx * rx) + y1 * y1 / (ry * ry)
        if over > 1 { rx *= sqrt(over); ry *= sqrt(over) }
        let n = rx * rx * ry * ry - rx * rx * y1 * y1 - ry * ry * x1 * x1
        let m = rx * rx * y1 * y1 + ry * ry * x1 * x1
        var k = m == 0 ? 0 : sqrt(max(0, n / m))
        if large == sweep { k = -k }
        let cx1 = k * rx * y1 / ry, cy1 = -k * ry * x1 / rx
        let cx = cosp * cx1 - sinp * cy1 + (a.x + b.x) / 2
        let cy = sinp * cx1 + cosp * cy1 + (a.y + b.y) / 2
        let t1 = atan2((y1 - cy1) / ry, (x1 - cx1) / rx)
        let t2 = atan2((-y1 - cy1) / ry, (-x1 - cx1) / rx)
        var dt = t2 - t1
        if sweep && dt < 0 { dt += 2 * .pi }
        if !sweep && dt > 0 { dt -= 2 * .pi }
        let parts = max(1, Int(ceil(abs(dt) / (.pi / 2) - 0.001)))
        let step = dt / CGFloat(parts)
        let h = 4 / 3 * tan(step / 4)
        func at(_ t: CGFloat) -> (CGPoint, CGPoint) {
            let c = cos(t), s = sin(t)
            let p = CGPoint(x: cx + rx * c * cosp - ry * s * sinp, y: cy + rx * c * sinp + ry * s * cosp)
            let v = CGPoint(x: -rx * s * cosp - ry * c * sinp, y: -rx * s * sinp + ry * c * cosp)
            return (p, v)
        }
        var t = t1
        for _ in 0..<parts {
            let (p0, v0) = at(t)
            let (p1, v1) = at(t + step)
            path.addCurve(to: p1,
                          control1: CGPoint(x: p0.x + h * v0.x, y: p0.y + h * v0.y),
                          control2: CGPoint(x: p1.x - h * v1.x, y: p1.y - h * v1.y))
            t += step
        }
    }
}
