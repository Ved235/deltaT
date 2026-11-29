import SwiftUI

/// Hand-built drawings shared across screens, in the anime look: thin ink line, gradient body,
/// one hard cel-shadow and a rim highlight.
enum Art {
    static func inked(_ ctx: GraphicsContext, _ p: Path, _ fill: Color, line: CGFloat = Theme.line) {
        ctx.fill(p, with: .color(fill))
        ctx.stroke(p, with: .color(Theme.ink), style: StrokeStyle(lineWidth: line, lineCap: .round, lineJoin: .round))
    }

    /// Fill with a top-to-bottom shaded gradient of `base` across `r`.
    static func shaded(_ ctx: GraphicsContext, _ p: Path, _ base: Color, in r: CGRect, line: CGFloat = Theme.line) {
        ctx.fill(p, with: .linearGradient(Gradient(colors: [base.mixed(.white, 0.25), base, base.mixed(.black, 0.45)]),
                                          startPoint: CGPoint(x: r.minX, y: r.minY), endPoint: CGPoint(x: r.maxX * 0.4 + r.minX * 0.6, y: r.maxY)))
        ctx.stroke(p, with: .color(Theme.ink), style: StrokeStyle(lineWidth: line, lineCap: .round, lineJoin: .round))
    }

    static func circle(_ c: CGPoint, _ r: CGFloat) -> Path { Path(ellipseIn: CGRect(x: c.x - r, y: c.y - r, width: 2 * r, height: 2 * r)) }

    /// Five-point star with a thin outline and a lit upper half.
    static func star(_ ctx: GraphicsContext, at c: CGPoint, r: CGFloat, fill: Color) {
        var p = Path()
        for i in 0..<10 {
            let a = -Double.pi / 2 + Double(i) * .pi / 5, rr = i.isMultiple(of: 2) ? r : r * 0.48
            let q = CGPoint(x: c.x + CGFloat(cos(a)) * rr, y: c.y + CGFloat(sin(a)) * rr)
            i == 0 ? p.move(to: q) : p.addLine(to: q)
        }
        p.closeSubpath()
        shaded(ctx, p, fill, in: CGRect(x: c.x - r, y: c.y - r, width: 2 * r, height: 2 * r), line: max(0.6, r * 0.12))
    }

    /// Four-point glint with a soft core: bright stars in the backdrops.
    static func sparkle(_ ctx: GraphicsContext, at c: CGPoint, r: CGFloat, color: Color) {
        var p = Path()
        p.move(to: CGPoint(x: c.x, y: c.y - r))
        p.addQuadCurve(to: CGPoint(x: c.x + r, y: c.y), control: c)
        p.addQuadCurve(to: CGPoint(x: c.x, y: c.y + r), control: c)
        p.addQuadCurve(to: CGPoint(x: c.x - r, y: c.y), control: c)
        p.addQuadCurve(to: CGPoint(x: c.x, y: c.y - r), control: c)
        ctx.fill(circle(c, r * 0.5), with: .radialGradient(Gradient(colors: [color.opacity(0.5), .clear]), center: c, startRadius: 0, endRadius: r * 0.5))
        ctx.fill(p, with: .color(color))
    }

    /// Astronaut helmet, three-quarter view: shell with a hard cel shadow, dark visor with reflections, neck ring.
    static func helmet(_ ctx: GraphicsContext, in rect: CGRect, accent: Color = Theme.orange, t: Double = 0) {
        let R = min(rect.width, rect.height) * 0.42
        let c = CGPoint(x: rect.midX, y: rect.midY - R * 0.08)
        // Neck ring
        let ring = Path(roundedRect: CGRect(x: c.x - R * 0.78, y: c.y + R * 0.72, width: R * 1.56, height: R * 0.42), cornerRadius: R * 0.2)
        shaded(ctx, ring, Theme.metal, in: ring.boundingRect)
        ctx.fill(Path(CGRect(x: c.x - R * 0.7, y: c.y + R * 0.86, width: R * 1.4, height: R * 0.07)), with: .color(accent))
        // Shell: shadow tone, then the lit part (a circle shifted toward the light) clipped to it
        let shell = circle(c, R)
        ctx.fill(shell, with: .color(Color(hex: 0x8D96AA)))
        ctx.drawLayer { l in
            l.clip(to: shell)
            l.fill(circle(CGPoint(x: c.x - R * 0.16, y: c.y - R * 0.14), R * 0.98),
                   with: .linearGradient(Gradient(colors: [Color(hex: 0xFFFFFF), Color(hex: 0xDCE2EE)]),
                                         startPoint: CGPoint(x: c.x - R, y: c.y - R), endPoint: CGPoint(x: c.x + R * 0.6, y: c.y + R)))
            // Reflected bounce light on the shadow side
            l.stroke(circle(c, R - 1.5), with: .color(Theme.cyan.opacity(0.35)), lineWidth: 1.2)
        }
        ctx.stroke(shell, with: .color(Theme.ink), lineWidth: Theme.line)
        // Side lamp
        let lamp = Path(roundedRect: CGRect(x: c.x + R * 0.78, y: c.y - R * 0.32, width: R * 0.26, height: R * 0.4), cornerRadius: R * 0.06)
        shaded(ctx, lamp, Theme.panelHi, in: lamp.boundingRect)
        ctx.fill(circle(CGPoint(x: c.x + R * 0.91, y: c.y - R * 0.12), R * 0.07), with: .color(Theme.cyan))
        ctx.fill(circle(CGPoint(x: c.x + R * 0.91, y: c.y - R * 0.12), R * 0.18),
                 with: .radialGradient(Gradient(colors: [Theme.cyan.opacity(0.6), .clear]), center: CGPoint(x: c.x + R * 0.91, y: c.y - R * 0.12), startRadius: 0, endRadius: R * 0.18))
        // Visor: gasket then glass
        let visorRect = CGRect(x: c.x - R * 0.72, y: c.y - R * 0.5, width: R * 1.42, height: R * 1.0)
        let gasket = Path(roundedRect: visorRect.insetBy(dx: -R * 0.07, dy: -R * 0.07), cornerRadius: R * 0.5)
        Art.inked(ctx, gasket, Color(hex: 0x3A4256))
        let visor = Path(roundedRect: visorRect, cornerRadius: R * 0.44)
        ctx.fill(visor, with: .linearGradient(Gradient(colors: [Color(hex: 0x1A2A4A), Color(hex: 0x070B16), Color(hex: 0x0B1830)]),
                                              startPoint: CGPoint(x: visorRect.minX, y: visorRect.minY), endPoint: CGPoint(x: visorRect.maxX, y: visorRect.maxY)))
        ctx.drawLayer { l in
            l.clip(to: visor)
            // Warm horizon reflection along the bottom, cool sky reflection on top
            l.fill(Path(ellipseIn: CGRect(x: visorRect.minX - R * 0.2, y: visorRect.maxY - R * 0.28, width: visorRect.width + R * 0.4, height: R * 0.6)),
                   with: .linearGradient(Gradient(colors: [accent.opacity(0.0), accent.opacity(0.55)]),
                                         startPoint: CGPoint(x: 0, y: visorRect.maxY - R * 0.28), endPoint: CGPoint(x: 0, y: visorRect.maxY)))
            var arc = Path()
            arc.addArc(center: CGPoint(x: visorRect.midX + R * 0.1, y: visorRect.maxY), radius: R * 0.95,
                       startAngle: .degrees(200), endAngle: .degrees(250), clockwise: false)
            l.stroke(arc, with: .color(.white.opacity(0.85)), style: StrokeStyle(lineWidth: R * 0.07, lineCap: .round))
            var arc2 = Path()
            arc2.addArc(center: CGPoint(x: visorRect.midX + R * 0.1, y: visorRect.maxY), radius: R * 0.8,
                        startAngle: .degrees(212), endAngle: .degrees(232), clockwise: false)
            l.stroke(arc2, with: .color(.white.opacity(0.45)), style: StrokeStyle(lineWidth: R * 0.035, lineCap: .round))
            var rng = SeededRNG(state: 5)
            for i in 0..<7 {
                let p = CGPoint(x: visorRect.minX + .random(in: 0.3...0.95, using: &rng) * visorRect.width,
                                y: visorRect.minY + .random(in: 0.15...0.6, using: &rng) * visorRect.height)
                let tw = 0.5 + 0.5 * abs(sin(t * 1.7 + Double(i)))
                l.fill(circle(p, R * 0.025), with: .color(.white.opacity(0.4 + 0.5 * tw)))
            }
        }
        ctx.stroke(visor, with: .color(Theme.ink), lineWidth: Theme.line)
    }

    /// Side profile of the CELESTIAL hull, nose up; `flame` 0...1 scales the engine plume.
    static func ship(_ ctx: GraphicsContext, in r: CGRect, flame: Double, t: Double) {
        let w = r.width, h = r.height, x0 = r.minX, y0 = r.minY
        func P(_ x: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x: x0 + x * w, y: y0 + y * h) }
        // Plume: additive, so it reads as light
        var glow = ctx
        glow.blendMode = .plusLighter
        for (i, c) in [Theme.orange, Theme.amber, Color.white].enumerated() {
            let k = CGFloat(1 - Double(i) * 0.3), len = CGFloat(0.12 + 0.28 * flame) * h * k * CGFloat(0.9 + 0.1 * sin(t * 30 + Double(i)))
            var f = Path()
            f.move(to: P(0.5 - 0.11 * k, 0.86))
            f.addQuadCurve(to: CGPoint(x: P(0.5, 0).x, y: P(0, 0.86).y + len), control: P(0.5 - 0.11 * k, 0.86 + 0.1))
            f.addQuadCurve(to: P(0.5 + 0.11 * k, 0.86), control: P(0.5 + 0.11 * k, 0.86 + 0.1))
            glow.fill(f, with: .color(c.opacity(0.75)))
        }
        // Fins
        for s in [CGFloat(-1), 1] {
            var fin = Path()
            fin.move(to: P(0.5 + s * 0.18, 0.5))
            fin.addLine(to: P(0.5 + s * 0.42, 0.8))
            fin.addLine(to: P(0.5 + s * 0.4, 0.92))
            fin.addLine(to: P(0.5 + s * 0.18, 0.82))
            fin.closeSubpath()
            shaded(ctx, fin, s < 0 ? Theme.red : Theme.red.mixed(.black, 0.35), in: fin.boundingRect)
        }
        // Body with a hard cel shadow down its right side
        var body = Path()
        body.move(to: P(0.5, 0.02))
        body.addCurve(to: P(0.72, 0.6), control1: P(0.68, 0.12), control2: P(0.74, 0.35))
        body.addLine(to: P(0.66, 0.88))
        body.addLine(to: P(0.34, 0.88))
        body.addLine(to: P(0.28, 0.6))
        body.addCurve(to: P(0.5, 0.02), control1: P(0.26, 0.35), control2: P(0.32, 0.12))
        ctx.fill(body, with: .linearGradient(Gradient(colors: [Theme.metalHi, Theme.metal]), startPoint: P(0.3, 0), endPoint: P(0.7, 1)))
        ctx.drawLayer { l in
            l.clip(to: body)
            l.fill(Path(CGRect(x: P(0.25, 0).x, y: P(0, 0.62).y, width: 0.5 * w, height: 0.06 * h)), with: .color(Theme.cyan))
            var shade = Path()
            shade.move(to: P(0.56, 0)); shade.addCurve(to: P(0.6, 0.9), control1: P(0.66, 0.3), control2: P(0.62, 0.6))
            shade.addLine(to: P(0.9, 0.9)); shade.addLine(to: P(0.9, 0)); shade.closeSubpath()
            l.fill(shade, with: .color(Theme.ink.opacity(0.35)))
            l.stroke(body.offsetBy(dx: 1.2, dy: 0.8), with: .color(.white.opacity(0.35)), lineWidth: 0.8)
        }
        ctx.stroke(body, with: .color(Theme.ink), lineWidth: Theme.line)
        // Window
        let win = P(0.5, 0.34)
        ctx.fill(circle(win, 0.1 * w), with: .linearGradient(Gradient(colors: [Color(hex: 0x9FE3FF), Color(hex: 0x1F4C7A)]),
                                                             startPoint: CGPoint(x: win.x, y: win.y - 0.1 * w), endPoint: CGPoint(x: win.x, y: win.y + 0.1 * w)))
        ctx.stroke(circle(win, 0.1 * w), with: .color(Theme.ink), lineWidth: Theme.line)
        ctx.fill(circle(CGPoint(x: win.x - 0.03 * w, y: win.y - 0.03 * w), 0.025 * w), with: .color(.white.opacity(0.9)))
    }
}

/// Deep space: soft nebula washes, fine star dust and a few bright glints. Backdrop for the lobby.
struct SpaceBackdrop: View {
    var drift = 1.0
    var body: some View {
        TimelineView(.animation(minimumInterval: 1 / 30)) { tl in
            let t = tl.date.timeIntervalSinceReferenceDate
            Canvas { ctx, size in
                ctx.fill(Path(CGRect(origin: .zero, size: size)),
                         with: .linearGradient(Gradient(colors: [Theme.bg2, Theme.bg, Color.black]),
                                               startPoint: .zero, endPoint: CGPoint(x: size.width * 0.3, y: size.height)))
                for (c, x, y, r) in [(Theme.violet, 0.2, 0.25, 0.7), (Theme.cyan, 0.85, 0.55, 0.55), (Theme.pink, 0.4, 0.9, 0.5)] {
                    let p = CGPoint(x: size.width * x, y: size.height * y), rr = max(size.width, size.height) * r
                    ctx.fill(Path(CGRect(origin: .zero, size: size)),
                             with: .radialGradient(Gradient(colors: [c.opacity(0.13), c.opacity(0.04), .clear]), center: p, startRadius: 0, endRadius: rr))
                }
                var rng = SeededRNG(state: 11)
                for i in 0..<180 {
                    let x = CGFloat.random(in: 0...1, using: &rng) * size.width
                    let y0 = CGFloat.random(in: 0...1, using: &rng)
                    let z = CGFloat.random(in: 0.2...1, using: &rng)
                    let warm = Double.random(in: 0...1, using: &rng)
                    let y = (y0 * size.height + CGFloat(t * 4 * drift) * z).truncatingRemainder(dividingBy: size.height)
                    let tw = 0.55 + 0.45 * abs(sin(t * 1.1 + Double(i)))
                    let col = warm > 0.8 ? Color(hex: 0xFFE2B8) : warm < 0.2 ? Color(hex: 0xBFD8FF) : Theme.snow
                    if i % 23 == 0 {
                        Art.sparkle(ctx, at: CGPoint(x: x, y: y), r: 7 * z * CGFloat(tw), color: col.opacity(0.95))
                    } else {
                        ctx.fill(Art.circle(CGPoint(x: x, y: y), 0.5 + 0.8 * z), with: .color(col.opacity(0.25 + 0.55 * tw * Double(z))))
                    }
                }
            }
        }
        .ignoresSafeArea()
    }
}

/// Astronaut helmet portrait (lobby role card).
struct HelmetBadge: View {
    var accent: Color = Theme.orange
    var body: some View {
        TimelineView(.animation(minimumInterval: 1 / 20)) { tl in
            Canvas { ctx, size in
                Art.helmet(ctx, in: CGRect(origin: .zero, size: size), accent: accent, t: tl.date.timeIntervalSinceReferenceDate)
            }
        }
    }
}

struct ShipBadge: View {
    var flame = 0.3
    var body: some View {
        TimelineView(.animation(minimumInterval: 1 / 30)) { tl in
            let t = tl.date.timeIntervalSinceReferenceDate
            Canvas { ctx, size in
                let bob = CGFloat(sin(t * 1.6)) * size.height * 0.03
                Art.ship(ctx, in: CGRect(x: 0, y: bob, width: size.width, height: size.height * 0.8), flame: flame, t: t)
            }
        }
    }
}
