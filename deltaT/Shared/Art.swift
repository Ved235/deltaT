import SwiftUI

/// Hand-built cartoon drawings shared across screens. Everything is flat colour + ink outline.
enum Art {
    static func inked(_ ctx: GraphicsContext, _ p: Path, _ fill: Color, line: CGFloat = 3) {
        ctx.fill(p, with: .color(fill))
        ctx.stroke(p, with: .color(Theme.ink), style: StrokeStyle(lineWidth: line, lineCap: .round, lineJoin: .round))
    }

    static func circle(_ c: CGPoint, _ r: CGFloat) -> Path { Path(ellipseIn: CGRect(x: c.x - r, y: c.y - r, width: 2 * r, height: 2 * r)) }

    /// Five-point star with an ink outline.
    static func star(_ ctx: GraphicsContext, at c: CGPoint, r: CGFloat, fill: Color) {
        var p = Path()
        for i in 0..<10 {
            let a = -Double.pi / 2 + Double(i) * .pi / 5, rr = i.isMultiple(of: 2) ? r : r * 0.48
            let q = CGPoint(x: c.x + CGFloat(cos(a)) * rr, y: c.y + CGFloat(sin(a)) * rr)
            i == 0 ? p.move(to: q) : p.addLine(to: q)
        }
        p.closeSubpath()
        inked(ctx, p, fill, line: max(1.5, r * 0.28))
    }

    /// Four-point twinkle used in the space backdrops.
    static func sparkle(_ ctx: GraphicsContext, at c: CGPoint, r: CGFloat, color: Color) {
        var p = Path()
        p.move(to: CGPoint(x: c.x, y: c.y - r))
        p.addQuadCurve(to: CGPoint(x: c.x + r, y: c.y), control: c)
        p.addQuadCurve(to: CGPoint(x: c.x, y: c.y + r), control: c)
        p.addQuadCurve(to: CGPoint(x: c.x - r, y: c.y), control: c)
        p.addQuadCurve(to: CGPoint(x: c.x, y: c.y - r), control: c)
        ctx.fill(p, with: .color(color))
    }

    /// The crew mascot: bubble-helmet astronaut in a white suit with coloured trim, front three-quarter view.
    /// Origin is the point between the feet; `right` flips the facing, and `facing` adjusts shoulder depth in side profile.
    static func astronaut(_ ctx: GraphicsContext, at p: CGPoint, right: Bool, walk: Double, moving: Bool,
                          facing: Double = -.pi / 3, trim: Color = Theme.orange, scale: CGFloat = 1) {
        var c = ctx
        c.translateBy(x: p.x, y: p.y)
        c.scaleBy(x: right ? scale : -scale, y: scale)
        let swing = moving ? CGFloat(sin(walk)) * 4 : CGFloat(sin(walk * 0.35)) * 0.45
        let bob = moving ? -abs(CGFloat(cos(walk))) * 2.5 : CGFloat(sin(walk * 0.25)) * 0.8
        // 0 = full front/back 3/4 stance (both shoulders wide); 1 = pure horizontal side profile (far shoulder tucked behind chest).
        let profile = moving ? pow(CGFloat(abs(cos(facing))), 2) : 0.15
        let suit = Color(hex: 0xEEF1FA), shade = Color(hex: 0xC5CCE0)

        c.fill(Path(ellipseIn: CGRect(x: -19, y: -5, width: 38, height: 10)), with: .color(Theme.ink.opacity(0.35)))
        // Legs and boots
        for (x, s) in [(CGFloat(-12), swing), (CGFloat(3), -swing)] {
            let leg = Path(roundedRect: CGRect(x: x, y: -15 + bob, width: 9, height: 14 + s * 0.5), cornerRadius: 4)
            inked(c, leg, shade, line: 2.5)
            inked(c, Path(roundedRect: CGRect(x: x - 1, y: -4 + s * 0.5 + bob * 0.3, width: 11, height: 5), cornerRadius: 2.5), trim, line: 2.5)
        }
        c.translateBy(x: 0, y: bob)

        // Far (leading) arm: drawn BEHIND the torso so the chest naturally occludes its backswing and side profile.
        var farArm = c
        farArm.translateBy(x: 13.5 - profile * 5.5, y: -33)
        farArm.rotate(by: .degrees(-15 * Double(1 - profile * 0.6) + Double(swing) * 6.5))
        inked(farArm, Path(roundedRect: CGRect(x: -4, y: 0, width: 8, height: 14.5), cornerRadius: 4), shade, line: 2.5)
        inked(farArm, circle(CGPoint(x: 0, y: 14.5), 3.4), trim, line: 2)

        // Backpack (behind), body, chest unit
        inked(c, Path(roundedRect: CGRect(x: -24, y: -40, width: 15, height: 26), cornerRadius: 5), trim)
        inked(c, Path(roundedRect: CGRect(x: -23, y: -36, width: 6, height: 7), cornerRadius: 2), Theme.snow, line: 2)
        inked(c, Path(roundedRect: CGRect(x: -15, y: -38, width: 29, height: 27), cornerRadius: 11), suit)
        c.fill(Path(roundedRect: CGRect(x: -13, y: -18, width: 25, height: 4), cornerRadius: 2), with: .color(shade))
        inked(c, Path(roundedRect: CGRect(x: 0, y: -31, width: 11, height: 9), cornerRadius: 3), Theme.screen, line: 2)
        c.fill(circle(CGPoint(x: 3.5, y: -26.5), 1.6), with: .color(Theme.green))
        c.fill(circle(CGPoint(x: 7.5, y: -26.5), 1.6), with: .color(Theme.red))

        // Near (trailing) arm: drawn IN FRONT of the torso on the near shoulder, swinging opposite the far arm.
        var nearArm = c
        nearArm.translateBy(x: -10.5 + profile * 4.5, y: -33)
        nearArm.rotate(by: .degrees(8 * Double(1 - profile) - Double(swing) * 6.5))
        inked(nearArm, Path(roundedRect: CGRect(x: -4, y: 0, width: 8, height: 15), cornerRadius: 4), suit, line: 2.5)
        inked(nearArm, circle(CGPoint(x: 0, y: 15), 3.5), trim, line: 2)
        // Collar, bubble helmet with a face inside, antenna
        inked(c, Path(roundedRect: CGRect(x: -12, y: -42, width: 26, height: 7), cornerRadius: 3.5), trim, line: 2.5)
        let head = CGPoint(x: 2, y: -56)
        c.fill(circle(head, 16), with: .color(Color(hex: 0xBFE9FF)))
        c.fill(circle(CGPoint(x: head.x + 2, y: head.y + 2), 10.5), with: .color(Color(hex: 0xFFD2AE)))
        c.stroke(circle(CGPoint(x: head.x + 2, y: head.y + 2), 10.5), with: .color(Theme.ink), lineWidth: 2)
        c.fill(circle(CGPoint(x: head.x + 1, y: head.y + 1), 2), with: .color(Theme.ink))
        c.fill(circle(CGPoint(x: head.x + 7.5, y: head.y + 1), 2), with: .color(Theme.ink))
        c.fill(circle(CGPoint(x: head.x + 9, y: head.y + 6), 2), with: .color(Theme.pink.opacity(0.7)))
        var smile = Path()
        smile.addArc(center: CGPoint(x: head.x + 4.5, y: head.y + 5), radius: 3, startAngle: .degrees(20), endAngle: .degrees(160), clockwise: false)
        c.stroke(smile, with: .color(Theme.ink), style: StrokeStyle(lineWidth: 1.6, lineCap: .round))
        var gloss = Path()
        gloss.addArc(center: head, radius: 11.5, startAngle: .degrees(200), endAngle: .degrees(250), clockwise: false)
        c.stroke(gloss, with: .color(.white.opacity(0.9)), style: StrokeStyle(lineWidth: 3, lineCap: .round))
        c.stroke(circle(head, 16), with: .color(Theme.ink), lineWidth: 3)
        var stalk = Path()
        stalk.move(to: CGPoint(x: head.x - 8, y: head.y - 13))
        stalk.addLine(to: CGPoint(x: head.x - 12, y: head.y - 22))
        c.stroke(stalk, with: .color(Theme.ink), style: StrokeStyle(lineWidth: 2.5, lineCap: .round))
        inked(c, circle(CGPoint(x: head.x - 12, y: head.y - 23), 3.5), trim, line: 2)
    }

    /// Side profile of the CELESTIAL hull, nose up; `flame` 0...1 scales the engine plume.
    static func ship(_ ctx: GraphicsContext, in r: CGRect, flame: Double, t: Double) {
        let w = r.width, h = r.height, x0 = r.minX, y0 = r.minY
        func P(_ x: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x: x0 + x * w, y: y0 + y * h) }
        // Plume
        for (i, c) in [Theme.orange, Theme.amber, Theme.snow].enumerated() {
            let k = CGFloat(1 - Double(i) * 0.3), len = CGFloat(0.12 + 0.28 * flame) * h * k * CGFloat(0.9 + 0.1 * sin(t * 30 + Double(i)))
            var f = Path()
            f.move(to: P(0.5 - 0.12 * k, 0.86))
            f.addQuadCurve(to: CGPoint(x: P(0.5, 0).x, y: P(0, 0.86).y + len), control: P(0.5 - 0.12 * k, 0.86 + 0.1))
            f.addQuadCurve(to: P(0.5 + 0.12 * k, 0.86), control: P(0.5 + 0.12 * k, 0.86 + 0.1))
            i == 0 ? inked(ctx, f, c, line: 2) : ctx.fill(f, with: .color(c))
        }
        // Fins
        for s in [CGFloat(-1), 1] {
            var fin = Path()
            fin.move(to: P(0.5 + s * 0.18, 0.5))
            fin.addLine(to: P(0.5 + s * 0.42, 0.8))
            fin.addLine(to: P(0.5 + s * 0.4, 0.92))
            fin.addLine(to: P(0.5 + s * 0.18, 0.82))
            fin.closeSubpath()
            inked(ctx, fin, Theme.red, line: 2.5)
        }
        // Body
        var body = Path()
        body.move(to: P(0.5, 0.02))
        body.addCurve(to: P(0.72, 0.6), control1: P(0.68, 0.12), control2: P(0.74, 0.35))
        body.addLine(to: P(0.66, 0.88))
        body.addLine(to: P(0.34, 0.88))
        body.addLine(to: P(0.28, 0.6))
        body.addCurve(to: P(0.5, 0.02), control1: P(0.26, 0.35), control2: P(0.32, 0.12))
        inked(ctx, body, Theme.metal, line: 3)
        var band = Path()
        band.addRect(CGRect(x: P(0.25, 0).x, y: P(0, 0.62).y, width: 0.5 * w, height: 0.08 * h))
        ctx.drawLayer { l in
            l.clip(to: body)
            l.fill(band, with: .color(Theme.cyan))
            l.fill(Path(CGRect(x: P(0.6, 0).x, y: y0, width: 0.2 * w, height: h)), with: .color(Theme.ink.opacity(0.12)))
        }
        ctx.stroke(body, with: .color(Theme.ink), lineWidth: 3)
        // Window
        let win = P(0.5, 0.34)
        inked(ctx, circle(win, 0.1 * w), Color(hex: 0x9EE3FF), line: 3)
        ctx.fill(circle(CGPoint(x: win.x - 0.03 * w, y: win.y - 0.03 * w), 0.03 * w), with: .color(.white.opacity(0.9)))
    }
}

/// Navy space with twinkling sparkles; the shared backdrop for lobby and Mission Control.
struct SpaceBackdrop: View {
    var drift = 1.0
    private static let stars: [(x: CGFloat, y0: CGFloat, z: CGFloat, sparkle: Bool)] = {
        var rng = SeededRNG(state: 11)
        return (0..<110).map { i in
            (.random(in: 0...1, using: &rng),
             .random(in: 0...1, using: &rng),
             .random(in: 0.3...1, using: &rng),
             i % 9 == 0)
        }
    }()

    var body: some View {
        TimelineView(.animation(minimumInterval: 1 / 30)) { tl in
            let t = tl.date.timeIntervalSinceReferenceDate
            Canvas { ctx, size in
                ctx.fill(Path(CGRect(origin: .zero, size: size)),
                         with: .linearGradient(Gradient(colors: [Theme.bg2, Theme.bg, Theme.bg]),
                                               startPoint: .zero, endPoint: CGPoint(x: size.width * 0.3, y: size.height)))
                var dim = Path(), mid = Path(), bright = Path()
                for (i, s) in Self.stars.enumerated() {
                    let x = s.x * size.width
                    let rawY = (s.y0 * size.height + CGFloat(t * 6 * drift) * s.z).truncatingRemainder(dividingBy: max(size.height, 1))
                    let y = rawY < 0 ? rawY + size.height : rawY
                    let tw = 0.45 + 0.55 * abs(sin(t * 1.3 + Double(i)))
                    if s.sparkle {
                        Art.sparkle(ctx, at: CGPoint(x: x, y: y), r: 5 * s.z * CGFloat(tw), color: Theme.snow.opacity(0.9))
                    } else {
                        let r = 1.2 * s.z
                        let rect = CGRect(x: x - r, y: y - r, width: 2 * r, height: 2 * r)
                        let alpha = 0.35 + 0.5 * tw * Double(s.z)
                        if alpha < 0.52 { dim.addEllipse(in: rect) }
                        else if alpha < 0.70 { mid.addEllipse(in: rect) }
                        else { bright.addEllipse(in: rect) }
                    }
                }
                ctx.fill(dim, with: .color(Theme.snow.opacity(0.42)))
                ctx.fill(mid, with: .color(Theme.snow.opacity(0.62)))
                ctx.fill(bright, with: .color(Theme.snow.opacity(0.82)))
            }
        }
        .ignoresSafeArea()
    }
}

/// Little crew mascot as a standalone view (lobby role card).
struct AstronautBadge: View {
    var trim: Color = Theme.orange
    var body: some View {
        TimelineView(.animation(minimumInterval: 1 / 24)) { tl in
            Canvas { ctx, size in
                Art.astronaut(ctx, at: CGPoint(x: size.width / 2 - 2, y: size.height - 6), right: true,
                              walk: tl.date.timeIntervalSinceReferenceDate * 4, moving: false, trim: trim,
                              scale: min(size.width / 54, size.height / 84))
            }
        }
    }
}

struct ShipBadge: View {
    var flame = 0.3
    var body: some View {
        TimelineView(.animation(minimumInterval: 1 / 24)) { tl in
            let t = tl.date.timeIntervalSinceReferenceDate
            Canvas { ctx, size in
                let bob = CGFloat(sin(t * 1.6)) * size.height * 0.03
                Art.ship(ctx, in: CGRect(x: 0, y: bob, width: size.width, height: size.height * 0.8), flame: flame, t: t)
            }
        }
    }
}
