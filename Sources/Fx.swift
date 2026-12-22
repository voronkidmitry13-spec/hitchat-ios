import SwiftUI

let fxDefault: String = { let m = Calendar.current.component(.month, from: Date()); return (m == 12 || m <= 2) ? "snow" : "off" }()

/// Falling effects over the top of the chats list: snow, leaves, sakura petals and matrix digits (same set as on Android).
/// Positions are a pure function of time, so nothing has to be stored between frames.
struct FxOverlay: View {
    @AppStorage("pref.fx") private var mode = fxDefault

    private struct P { let x0, y0, r, vy, vx, rot, vrot, ph, sw, c: Double }
    @State private var parts: [P] = (0..<44).map { _ in
        P(x0: .random(in: 0...1), y0: .random(in: 0...1), r: .random(in: 0...1), vy: .random(in: 0...1), vx: .random(in: -1...1),
          rot: .random(in: 0...360), vrot: .random(in: -110...110), ph: .random(in: 0...6.28), sw: .random(in: 8...22), c: .random(in: 0...1))
    }

    var body: some View {
        if mode != "off" {
            TimelineView(.animation) { tl in
                Canvas { ctx, size in
                    let t = tl.date.timeIntervalSinceReferenceDate
                    if mode == "matrix" { drawMatrix(&ctx, size, t) } else { drawParts(&ctx, size, t) }
                }
            }
            .mask(LinearGradient(colors: [.black, .black, .clear], startPoint: .top, endPoint: .bottom))
            .allowsHitTesting(false)
        }
    }

    private func drawParts(_ ctx: inout GraphicsContext, _ size: CGSize, _ t: Double) {
        let month = Calendar.current.component(.month, from: Date())
        let green = (3...8).contains(month)
        for p in parts {
            let r = mode == "snow" ? 1.7 + p.r * 1.9 : 6 + p.r * 5
            let vy = mode == "snow" ? 14 + p.vy * 22 : 18 + p.vy * 24
            let span = Double(size.height) + 40
            let y = (p.y0 * span + vy * t).truncatingRemainder(dividingBy: span) - 20
            let w = Double(size.width) + 40
            var x = (p.x0 * w + (p.vx * 10) * t + sin(p.ph + t * 1.6) * p.sw * 0.6).truncatingRemainder(dividingBy: w)
            if x < 0 { x += w }
            x -= 20
            let a = p.rot + p.vrot * t
            var c = ctx
            c.translateBy(x: x, y: y)
            c.rotate(by: .degrees(a))
            switch mode {
            case "snow":
                c.fill(Path(ellipseIn: CGRect(x: -r, y: -r, width: r * 2, height: r * 2)), with: .color(Color(hex: "C9E2FF").opacity(0.9)))
            case "sakura":
                let petal = Path(ellipseIn: CGRect(x: -r, y: -r * 0.55, width: r * 2, height: r * 1.1))
                c.fill(petal, with: .color(Color(hex: p.c > 0.5 ? "FFB7D0" : "FF8FB8").opacity(0.9)))
            default:
                let hue = green ? ["4CAF50", "7CB342", "2E7D32"] : ["E65100", "F57C00", "BF360C"]
                let petal = Path(ellipseIn: CGRect(x: -r, y: -r * 0.5, width: r * 2, height: r))
                c.fill(petal, with: .color(Color(hex: hue[Int(p.c * 2.99)]).opacity(0.9)))
            }
        }
    }

    private func drawMatrix(_ ctx: inout GraphicsContext, _ size: CGSize, _ t: Double) {
        let step: CGFloat = 16
        let n = max(6, Int(size.width / step))
        for i in 0..<n {
            let seed = Double(i) * 12.9898
            let speed = 36 + (sin(seed) * 0.5 + 0.5) * 54
            let len = 9
            let span = Double(size.height) + Double(len) * 15
            let head = ((sin(seed * 3.1) * 0.5 + 0.5) * span + speed * t).truncatingRemainder(dividingBy: span)
            for k in 0..<len {
                let y = head - Double(k) * 15
                if y < -10 || y > Double(size.height) + 10 { continue }
                let digit = (Int(t * 8) + k * 3 + i * 7) % 10
                let a = k == 0 ? 1.0 : max(0.05, 0.75 - Double(k) * 0.09)
                ctx.draw(Text("\(digit)").font(.system(size: 13, weight: .bold, design: .monospaced)).foregroundColor(Color(hex: "3DDC84").opacity(a)),
                         at: CGPoint(x: CGFloat(i) * step + step / 2, y: CGFloat(y)))
            }
        }
    }
}
