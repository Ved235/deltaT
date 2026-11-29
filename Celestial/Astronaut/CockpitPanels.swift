import SwiftUI

/// One console mounted in the instrument face: bezel, live preview screen, caution sign, a row of keys.
/// Tapping it (handled by `CockpitView`) opens the full puzzle in a modal.
struct StationPanel: View {
    let station: Station
    let ship: Ship
    let pressed: Bool

    static func tint(_ m: Module) -> Color {
        switch m {
        case .navigation: Theme.cyan
        case .comms: Theme.orange
        case .shields: Color(hex: 0x6E9BFF)
        case .electrical: Theme.amber
        case .reactor: Theme.pink
        }
    }

    private var module: Module? { if case .module(let m) = station { m } else { nil } }

    var body: some View {
        let ok = module.map { ship.solved.contains($0) } ?? (ship.phase == .won)
        let tint = ok ? Theme.green : module.map(Self.tint) ?? Theme.amber
        VStack(spacing: 6) {
            ZStack(alignment: .top) {
                ScreenGlass(radius: 6, tint: tint)
                preview(ok: ok, tint: tint)
                    .padding(.horizontal, 8).padding(.top, 20).padding(.bottom, 6)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                HStack(spacing: 4) {
                    Text(module?.room ?? "CHARGE").font(.system(size: 10, weight: .heavy).width(.expanded))
                        .foregroundStyle(tint.mixed(.white, 0.4)).glow(tint, 3).lineLimit(1).minimumScaleFactor(0.6)
                    Spacer(minLength: 2)
                    if ok {
                        Lamp(on: true, tint: Theme.green, size: 8)
                    } else if module != nil {
                        WarningSign(size: 16)
                    } else {
                        StrikeLights(strikes: ship.strikes, size: 11)
                    }
                }
                .padding(.horizontal, 7).padding(.top, 5)
            }
            .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
            keys(tint: tint)
        }
        .padding(8)
        .background(Bezel())
        .overlay {
            RoundedRectangle(cornerRadius: 9, style: .continuous)
                .strokeBorder(Theme.amber.opacity(pressed ? 0.95 : 0), lineWidth: 2)
                .shadow(color: Theme.amber.opacity(pressed ? 0.8 : 0), radius: 8)
        }
    }

    @ViewBuilder private func preview(ok: Bool, tint: Color) -> some View {
        if ok && module != nil {
            VStack(spacing: 3) {
                Image(systemName: "checkmark.seal.fill").font(.system(size: 26, weight: .bold)).foregroundStyle(Theme.green).glow(Theme.green, 6)
                Text("SEALED").font(.system(size: 10, weight: .heavy).width(.expanded)).foregroundStyle(Theme.green.opacity(0.8))
            }
        } else {
            switch module {
            case nil: CorePreview(ship: ship)
            case .navigation?: RadarPreview(tint: tint)
            case .comms?: CommsPreview(codes: ship.bomb.wordCodes, tint: tint)
            case .electrical?: WiresPreview(colors: ship.bomb.left.map { $0.color.color }, tint: tint)
            case .reactor?: GlyphPreview(glyphs: ship.bomb.glyphs, tint: tint)
            case .shields?: HexPreview(tint: tint)
            }
        }
    }

    private func keys(tint: Color) -> some View {
        HStack(spacing: 5) {
            ForEach(0..<4, id: \.self) { i in
                RoundedRectangle(cornerRadius: 2.5)
                    .fill(LinearGradient(colors: [Color(hex: 0x3A4357), Color(hex: 0x171C28)], startPoint: .top, endPoint: .bottom))
                    .overlay(alignment: .top) {
                        Capsule().fill(i == 0 ? tint : Theme.panelHi).frame(height: 2).padding(.horizontal, 3).padding(.top, 2)
                            .shadow(color: i == 0 ? tint : .clear, radius: 2)
                    }
                    .overlay(RoundedRectangle(cornerRadius: 2.5).strokeBorder(Theme.ink, lineWidth: 0.8))
            }
            Circle()
                .fill(AngularGradient(colors: [Theme.metalHi, Theme.metal.mixed(.black, 0.5), Theme.metalHi, Theme.metal.mixed(.black, 0.5), Theme.metalHi], center: .center))
                .overlay(Rectangle().fill(Theme.ink).frame(width: 1.2).padding(.vertical, 2).rotationEffect(.degrees(35)))
                .overlay(Circle().strokeBorder(Theme.ink, lineWidth: 0.8))
                .frame(width: 13, height: 13)
        }
        .frame(height: 13)
    }
}

/// Machined gunmetal bezel around a cockpit display.
private struct Bezel: View {
    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 9, style: .continuous)
        shape.fill(LinearGradient(colors: [Color(hex: 0x3B4458), Color(hex: 0x222939), Color(hex: 0x121620)], startPoint: .top, endPoint: .bottom))
            .overlay {
                shape.fill(Color.black.opacity(0.2))
                    .mask(LinearGradient(stops: [.init(color: .clear, location: 0.62), .init(color: .black, location: 0.62)], startPoint: .top, endPoint: .bottom))
            }
            .compositingGroup()
            .mangaTone(spacing: 3.5, strength: 1, lo: 0.03, hi: 0.24)
            .overlay(shape.inset(by: 1.3).stroke(LinearGradient(colors: [.white.opacity(0.3), .clear], startPoint: .top, endPoint: .center), lineWidth: 0.7))
            .overlay(shape.strokeBorder(Theme.ink, lineWidth: Theme.line))
            .shadow(color: .black.opacity(0.7), radius: 4, y: 3)
    }
}

// MARK: - Screen previews (glanceable; the real puzzle is in the modal)

private struct CorePreview: View {
    let ship: Ship
    var body: some View {
        let low = ship.remaining < 60
        VStack(spacing: 5) {
            GlowClock(text: clock(ship.remaining), tint: low ? Theme.red : Theme.amber, size: 24)
            HStack(spacing: 5) {
                ForEach(Module.allCases) { m in Lamp(on: true, tint: ship.solved.contains(m) ? Theme.green : Theme.red, size: 8) }
            }
            Text("SINGULARITY CHARGE · ARMED").font(.system(size: 7, weight: .bold).width(.expanded)).foregroundStyle(Theme.red.opacity(0.7))
                .lineLimit(1).minimumScaleFactor(0.5)
        }
    }
}

private struct RadarPreview: View {
    let tint: Color
    var body: some View {
        TimelineView(.animation(minimumInterval: 1 / 30)) { tl in
            let t = tl.date.timeIntervalSinceReferenceDate
            Canvas { ctx, size in
                let c = CGPoint(x: size.width / 2, y: size.height / 2), r = min(size.width, size.height) / 2 - 2
                for k in [1.0, 0.66, 0.33] { ctx.stroke(Art.circle(c, r * CGFloat(k)), with: .color(tint.opacity(0.35)), lineWidth: 0.7) }
                var cross = Path()
                cross.move(to: CGPoint(x: c.x - r, y: c.y)); cross.addLine(to: CGPoint(x: c.x + r, y: c.y))
                cross.move(to: CGPoint(x: c.x, y: c.y - r)); cross.addLine(to: CGPoint(x: c.x, y: c.y + r))
                ctx.stroke(cross, with: .color(tint.opacity(0.25)), lineWidth: 0.6)
                let a = Angle.radians(t * 1.8)
                var wedge = Path()
                wedge.move(to: c)
                wedge.addArc(center: c, radius: r, startAngle: a - .degrees(50), endAngle: a, clockwise: false)
                wedge.closeSubpath()
                ctx.fill(wedge, with: .conicGradient(Gradient(colors: [.clear, tint.opacity(0.5)]), center: c, angle: a - .degrees(50)))
                var rng = SeededRNG(state: 3)
                for _ in 0..<5 {
                    let p = CGPoint(x: c.x + .random(in: -0.7...0.7, using: &rng) * r, y: c.y + .random(in: -0.7...0.7, using: &rng) * r)
                    ctx.fill(Art.circle(p, 1.6), with: .color(tint))
                }
            }
            .shadow(color: tint.opacity(0.6), radius: 3)
        }
    }
}

private struct CommsPreview: View {
    let codes: [String]
    let tint: Color
    var body: some View {
        TimelineView(.animation(minimumInterval: 1 / 30)) { tl in
            let t = tl.date.timeIntervalSinceReferenceDate
            let on = MorseLamp.isOn(codes, at: t)
            VStack(spacing: 4) {
                Canvas { ctx, size in
                    var p = Path()
                    for i in 0...60 {
                        let x = size.width * CGFloat(i) / 60
                        let amp = on ? 0.42 : 0.08
                        let y = size.height / 2 + size.height * CGFloat(amp * sin(Double(i) * 0.7 + t * 9) * sin(Double(i) * 0.13 + t))
                        i == 0 ? p.move(to: CGPoint(x: x, y: y)) : p.addLine(to: CGPoint(x: x, y: y))
                    }
                    ctx.stroke(p, with: .color(tint), lineWidth: 1.2)
                }
                .shadow(color: tint.opacity(0.7), radius: 3)
                HStack(spacing: 4) {
                    Lamp(on: on, tint: tint, size: 7)
                    Text("RX · INCOMING").font(.system(size: 7, weight: .bold).width(.expanded)).foregroundStyle(tint.opacity(0.75))
                }
            }
        }
    }
}

private struct WiresPreview: View {
    let colors: [Color]
    let tint: Color
    var body: some View {
        Canvas { ctx, size in
            for (i, c) in colors.enumerated() {
                let y = size.height * (CGFloat(i) + 0.5) / CGFloat(max(colors.count, 1))
                var p = Path()
                p.move(to: CGPoint(x: 6, y: y))
                p.addCurve(to: CGPoint(x: size.width * 0.42, y: y + 6), control1: CGPoint(x: size.width * 0.2, y: y), control2: CGPoint(x: size.width * 0.3, y: y + 8))
                ctx.stroke(p, with: .color(Theme.ink), style: StrokeStyle(lineWidth: 5, lineCap: .round))
                ctx.stroke(p, with: .color(c), style: StrokeStyle(lineWidth: 3, lineCap: .round))
                let sock = CGRect(x: size.width - 22, y: y - 4, width: 14, height: 8)
                ctx.fill(Path(roundedRect: sock, cornerRadius: 2), with: .color(Theme.panelHi))
                ctx.stroke(Path(roundedRect: sock, cornerRadius: 2), with: .color(tint.opacity(0.6)), lineWidth: 0.8)
            }
            var spark = Path()
            spark.move(to: CGPoint(x: size.width * 0.45, y: size.height * 0.5))
            spark.addLine(to: CGPoint(x: size.width * 0.52, y: size.height * 0.38))
            spark.addLine(to: CGPoint(x: size.width * 0.5, y: size.height * 0.55))
            spark.addLine(to: CGPoint(x: size.width * 0.58, y: size.height * 0.45))
            ctx.stroke(spark, with: .color(tint), lineWidth: 1.2)
        }
        .shadow(color: tint.opacity(0.5), radius: 3)
    }
}

private struct GlyphPreview: View {
    let glyphs: [String]
    let tint: Color
    var body: some View {
        HStack(spacing: 6) {
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 3), count: 3), spacing: 3) {
                ForEach(glyphs, id: \.self) { g in
                    Image(systemName: g).font(.system(size: 11, weight: .semibold)).foregroundStyle(tint.opacity(0.8))
                        .frame(maxWidth: .infinity, minHeight: 15)
                        .overlay(RoundedRectangle(cornerRadius: 2).strokeBorder(tint.opacity(0.3), lineWidth: 0.6))
                }
            }
            TimelineView(.animation(minimumInterval: 1 / 20)) { tl in
                let p = 0.55 + 0.35 * sin(tl.date.timeIntervalSinceReferenceDate * 1.3)
                GeometryReader { g in
                    VStack(spacing: 0) {
                        Spacer(minLength: 0)
                        Rectangle().fill(LinearGradient(colors: [Theme.red, tint], startPoint: .top, endPoint: .bottom)).frame(height: g.size.height * p)
                    }
                    .overlay(Rectangle().strokeBorder(tint.opacity(0.5), lineWidth: 0.7))
                }
                .frame(width: 7)
            }
        }
        .shadow(color: tint.opacity(0.5), radius: 2)
    }
}

private struct HexPreview: View {
    let tint: Color
    var body: some View {
        Canvas { ctx, size in
            let r = min(size.width / 5.3, size.height / 5.5)
            for n in 1...7 {
                let o = HexFlower.offset(n, r: r)
                let c = CGPoint(x: size.width / 2 + o.x, y: size.height / 2 + o.y)
                let rect = CGRect(x: c.x - r, y: c.y - r * 0.866, width: 2 * r, height: 1.732 * r)
                ctx.fill(Hexagon().path(in: rect), with: .color(tint.opacity(0.08)))
                ctx.stroke(Hexagon().path(in: rect), with: .color(tint.opacity(0.7)), lineWidth: 0.9)
            }
        }
        .shadow(color: tint.opacity(0.6), radius: 3)
    }
}

// MARK: - Intercom

/// Crew intercom on the right console: the clocks, lit brightest in the cockpit.
struct IntercomPanel: View {
    let ship: Ship
    let beta: Double
    var body: some View {
        let low = ship.remaining < 60
        HStack(spacing: 8) {
            SpeakerGrille()
            .frame(width: 46)
            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 4) {
                    PhaseAnimator([false, true]) { on in Lamp(on: on, tint: Theme.green, size: 7) } animation: { _ in .easeInOut(duration: 0.9) }
                    Text("INTERCOM · MISSION CONTROL").font(.system(size: 7, weight: .heavy).width(.expanded)).foregroundStyle(Theme.snow.opacity(0.5))
                        .lineLimit(1).minimumScaleFactor(0.5)
                }
                Text("SHIP CLOCK").font(.system(size: 7, weight: .bold).width(.expanded)).foregroundStyle(Theme.amber.opacity(0.6))
                GlowClock(text: clock(ship.remaining), tint: low ? Theme.red : Theme.amber, size: 22)
                HStack(spacing: 10) {
                    VStack(alignment: .leading, spacing: 0) {
                        Text("EARTH").font(.system(size: 6, weight: .bold).width(.expanded)).foregroundStyle(Theme.cyan.opacity(0.6))
                        GlowClock(text: "+" + clock(ship.earth), tint: Theme.cyan, size: 11)
                    }
                    VStack(alignment: .leading, spacing: 0) {
                        Text("v / c").font(.system(size: 6, weight: .bold).width(.expanded)).foregroundStyle(Theme.pink.opacity(0.6))
                        GlowClock(text: String(format: "%.3f", beta), tint: Theme.pink, size: 11)
                    }
                }
            }
            .padding(6)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
            .background(ScreenGlass(radius: 6, tint: Theme.amber))
        }
        .padding(7)
        .background(Bezel())
    }
}
