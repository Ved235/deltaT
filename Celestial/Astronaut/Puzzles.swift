import SwiftUI

/// Modal console window opened from a cockpit panel. The ship clock keeps running underneath.
struct ConsoleOverlay: View {
    let station: Station
    let ship: Ship

    private var module: Module? {
        switch station {
        case .module(let m): m
        case .core: nil
        }
    }

    var body: some View {
        let ok = module.map { ship.solved.contains($0) } ?? false
        let tint = ok ? Theme.green : module.map(StationPanel.tint) ?? Theme.amber
        let low = ship.remaining < 60
        ZStack {
            Color.clear.contentShape(Rectangle()).ignoresSafeArea().onTapGesture { ship.open = nil }
            VStack(spacing: 8) {
                HStack(spacing: 10) {
                    if ok { Lamp(on: true, tint: Theme.green, size: 14) } else { WarningSign(size: 22) }
                    VStack(alignment: .leading, spacing: 0) {
                        Text(module.map { "\($0.room) CONSOLE · FAULT" } ?? "CORE · SINGULARITY CHARGE").caption(tint.opacity(0.8))
                        Text(module?.title ?? "CHARGE STATUS").font(Theme.display(15)).foregroundStyle(Theme.snow)
                    }
                    Spacer()
                    GlowClock(text: clock(ship.remaining), tint: low ? Theme.red : Theme.amber, size: 18)
                    Button { ship.open = nil } label: { IconChip(symbol: "xmark", fill: Theme.panelHi, tint: Theme.snow, size: 30) }
                }
                .padding(.horizontal, 4)
                content
                    .foregroundStyle(Theme.snow)
                    .padding(10)
                    .background(ScreenGlass(radius: 10, tint: tint))
            }
            .padding(.horizontal, 12).padding(.top, 10).padding(.bottom, 12)
            .background(Slab(fill: Color(hex: 0x1E2535), radius: 18, drop: 10))
            .overlay(alignment: .topLeading) { Screws() }
            .overlay {
                RoundedRectangle(cornerRadius: 18, style: .continuous).strokeBorder(tint.opacity(0.35), lineWidth: Theme.line)
                    .padding(3).allowsHitTesting(false)
            }
            .frame(maxWidth: 680)
            .padding(.horizontal, 40).padding(.vertical, 10)
        }
    }

    @ViewBuilder private var content: some View {
        switch module {
        case nil: CoreStatus(ship: ship)
        case let m? where ship.solved.contains(m):
            Label("LOCK SEALED", systemImage: "checkmark.seal.fill").font(Theme.display(16)).foregroundStyle(Theme.green).glow(Theme.green, 6)
                .frame(maxWidth: .infinity, minHeight: 160)
        case .comms?: MorsePuzzle(ship: ship)
        case .electrical?: WirePuzzle(ship: ship)
        case .reactor?: GlyphPuzzle(ship: ship)
        case .shields?: ShieldPuzzle(ship: ship)
        case .navigation?: NavPuzzle(ship: ship)
        }
    }
}

/// Four machined screws in the casing corners.
private struct Screws: View {
    var body: some View {
        GeometryReader { g in
            ForEach(0..<4, id: \.self) { i in
                ZStack {
                    Circle().fill(LinearGradient(colors: [Theme.metalHi, Theme.metal.mixed(.black, 0.5)], startPoint: .topLeading, endPoint: .bottomTrailing))
                        .overlay(Circle().strokeBorder(Theme.ink, lineWidth: 0.8))
                    Rectangle().fill(Theme.ink).frame(width: 5, height: 1).rotationEffect(.degrees(Double(i) * 35 + 20))
                }
                .frame(width: 7, height: 7)
                .position(x: i % 2 == 0 ? 8 : g.size.width - 8, y: i < 2 ? 8 : g.size.height - 8)
            }
        }
        .allowsHitTesting(false)
    }
}

private struct CoreStatus: View {
    let ship: Ship
    var body: some View {
        HStack(spacing: 18) {
            VStack(spacing: 14) {
                GlowClock(text: clock(ship.remaining), tint: ship.remaining < 60 ? Theme.red : Theme.amber, size: 42)
                StrikeLights(strikes: ship.strikes)
                Text("Every lock has a console on the flight deck: look around and tap one. Describe what you see; Mission Control holds the manual.")
                    .font(Theme.font(13, .medium)).foregroundStyle(Theme.snow.opacity(0.6)).multilineTextAlignment(.center)
            }
            .frame(maxWidth: .infinity)
            VStack(spacing: 6) {
                ForEach(Module.allCases) { m in
                    let ok = ship.solved.contains(m)
                    HStack {
                        IconChip(symbol: m.icon, fill: ok ? Theme.green : Theme.panelHi, tint: ok ? Theme.ink : Theme.snow, size: 24)
                        Text(m.room).font(Theme.font(13, .heavy))
                        Spacer()
                        if !ok { WarningSign(size: 14) }
                        Text(ok ? "SEALED" : "ARMED").font(Theme.font(11, .heavy)).foregroundStyle(ok ? Theme.green : Theme.red.mixed(.white, 0.3))
                            .glow(ok ? Theme.green : Theme.red, 3)
                    }
                    .padding(.horizontal, 8).padding(.vertical, 4)
                    .background(Slab(fill: Theme.panel, radius: 8, drop: 1))
                }
            }
            .frame(maxWidth: .infinity)
        }
    }
}

// MARK: - 1 · Comms: stellar morse

private struct MorsePuzzle: View {
    let ship: Ship
    @State private var entry = ""
    @FocusState private var typing: Bool
    private var codes: [String] { ship.bomb.wordCodes }

    var body: some View {
        HStack(alignment: .top, spacing: 16) {
            VStack(alignment: .leading, spacing: 12) {
              HStack {
                  Text("INCOMING TRANSMISSION").caption()
                  Spacer()
                  MorseLamp(codes: codes)
              }
              Flow(spacing: 8, lineSpacing: 8) {
                  ForEach(Array(codes.enumerated()), id: \.offset) { i, code in
                      VStack(spacing: 6) {
                          MorseGlyphs(code: code, unit: 11, glowing: true)
                          Text("\(i + 1)").caption()
                      }
                      .padding(10)
                      .background(Slab(fill: Theme.panel, radius: 8, drop: 1))
                  }
              }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            VStack(spacing: 12) {
              TextField("", text: $entry, prompt: Text("DECODED WORD").foregroundStyle(Theme.amber.opacity(0.3)))
                  .font(Theme.mono(20)).multilineTextAlignment(.center).codeField()
                  .focused($typing).onSubmit(transmit)
                  .foregroundStyle(Theme.amber.mixed(.white, 0.4)).tint(Theme.amber)
                  .padding(12).background(ScreenGlass(radius: 9, tint: Theme.amber))
              Button("TRANSMIT", action: transmit).buttonStyle(KeyButton()).disabled(entry.isEmpty)
            }
            .frame(width: 220)
        }
    }

    private func transmit() {
        guard !entry.isEmpty else { return }
        if entry.uppercased().filter(\.isLetter) == ship.bomb.word { ship.solve(.comms) } else { ship.strike(); entry = "" }
    }
}

/// Blinks the transmission on loop (dot = 1 unit, dash = 3, gaps 1 / 3 / 7).
struct MorseLamp: View {
    let codes: [String]
    var body: some View {
        TimelineView(.animation) { tl in
            let on = Self.isOn(codes, at: tl.date.timeIntervalSinceReferenceDate)
            Lamp(on: on, tint: Theme.amber, size: 20)
        }
    }

    static func isOn(_ codes: [String], at t: Double) -> Bool {
        let unit = 0.22
        var spans: [(Bool, Double)] = []
        for c in codes {
            for s in c { spans += [(true, s == "." ? 1 : 3), (false, 1)] }
            spans.append((false, 2))
        }
        spans.append((false, 4))
        var x = t.truncatingRemainder(dividingBy: spans.reduce(0) { $0 + $1.1 } * unit) / unit
        for (on, len) in spans {
            if x < len { return on }
            x -= len
        }
        return false
    }
}

// MARK: - 2 · Electrical: wiring

private struct WirePuzzle: View {
    let ship: Ship
    @State private var links: [Int: Int] = [:]     // left → right
    @State private var drag: (from: Int, to: CGPoint)?

    var body: some View {
        let bomb = ship.bomb
        HStack(spacing: 16) {
            GeometryReader { g in
                let lp = (0..<3).map { CGPoint(x: 46, y: g.size.height * (CGFloat($0) + 0.5) / 3) }
                let rp = (0..<3).map { CGPoint(x: g.size.width - 46, y: g.size.height * (CGFloat($0) + 0.5) / 3) }
                ZStack {
                    Canvas { ctx, _ in
                        for (l, r) in links { cable(ctx, lp[l], rp[r], bomb.left[l].color.color) }
                        if let drag { cable(ctx, lp[drag.from], drag.to, bomb.left[drag.from].color.color) }
                    }
                    ForEach(0..<3, id: \.self) { i in
                        Plug(wire: bomb.left[i], left: true).position(lp[i])
                        Plug(wire: bomb.right[i], left: false).position(rp[i])
                    }
                }
                .contentShape(Rectangle())
                .gesture(
                    DragGesture(minimumDistance: 0)
                        .onChanged { v in
                            if let d = drag { drag = (d.from, v.location) }
                            else if let i = lp.firstIndex(where: { hypot($0.x - v.startLocation.x, $0.y - v.startLocation.y) < 44 }) {
                                links[i] = nil
                                drag = (i, v.location)
                            }
                        }
                        .onEnded { v in
                            if let d = drag, let j = rp.firstIndex(where: { hypot($0.x - v.location.x, $0.y - v.location.y) < 48 }) {
                                links = links.filter { $0.value != j }
                                links[d.from] = j
                                Sound.play(.toggle)
                            }
                            drag = nil
                        }
                )
            }
            .frame(height: 220)
            VStack(spacing: 10) {
                Text("DRAG EACH LEFT WIRE TO A RIGHT SOCKET").caption().multilineTextAlignment(.center)
                Spacer(minLength: 0)
                Button("RESET") { links = [:] }.buttonStyle(KeyButton(tint: Theme.metal))
                Button("SEAL PANEL") {
                    if (0..<3).allSatisfy({ links[$0] == bomb.wiring[$0] }) { ship.solve(.electrical) } else { ship.strike(); links = [:] }
                }
                .buttonStyle(KeyButton()).disabled(links.count < 3)
            }
            .frame(width: 180, height: 220)
        }
    }

    private func cable(_ ctx: GraphicsContext, _ a: CGPoint, _ b: CGPoint, _ c: Color) {
        var p = Path()
        p.move(to: a)
        p.addCurve(to: b, control1: CGPoint(x: a.x + 90, y: a.y), control2: CGPoint(x: b.x - 90, y: b.y))
        ctx.stroke(p.offsetBy(dx: 0, dy: 4), with: .color(.black.opacity(0.45)), style: StrokeStyle(lineWidth: 10, lineCap: .round))   // cast shadow
        ctx.stroke(p, with: .color(Theme.ink), style: StrokeStyle(lineWidth: 10, lineCap: .round))
        ctx.stroke(p, with: .color(c), style: StrokeStyle(lineWidth: 8, lineCap: .round))
        ctx.stroke(p.offsetBy(dx: 0, dy: 2), with: .color(.black.opacity(0.3)), style: StrokeStyle(lineWidth: 3, lineCap: .round))
        ctx.stroke(p.offsetBy(dx: 0, dy: -2), with: .color(.white.opacity(0.45)), style: StrokeStyle(lineWidth: 1.2, lineCap: .round))
    }
}

private struct Plug: View {
    let wire: Wire, left: Bool
    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 6)
                .fill(LinearGradient(colors: [wire.color.color.mixed(.white, 0.3), wire.color.color, wire.color.color.mixed(.black, 0.45)], startPoint: .top, endPoint: .bottom))
                .frame(width: 42, height: 24)
                .overlay(RoundedRectangle(cornerRadius: 6).inset(by: 1.5).stroke(.white.opacity(0.35), lineWidth: 0.6))
                .overlay(RoundedRectangle(cornerRadius: 6).strokeBorder(Theme.ink, lineWidth: Theme.line))
            Text(labels[wire.label]).font(Theme.font(14, .heavy)).foregroundStyle(Theme.ink)
                .frame(width: 26, height: 26).background(Circle().fill(LinearGradient(colors: [Theme.paper, Theme.paper2], startPoint: .top, endPoint: .bottom)))
                .overlay(Circle().strokeBorder(Theme.ink, lineWidth: Theme.line))
                .offset(x: left ? -34 : 34)
        }
    }
}

// MARK: - 3 · Reactor: manifold seals

private struct GlyphPuzzle: View {
    let ship: Ship
    @State private var progress = 0

    var body: some View {
        let bomb = ship.bomb
        HStack(spacing: 16) {
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 10), count: 3), spacing: 10) {
                ForEach(bomb.glyphs, id: \.self) { g in
                    let done = bomb.glyphAnswer.prefix(progress).contains(g)
                    Button { press(g) } label: {
                        Image(systemName: g).font(.system(size: 32, weight: .bold))
                            .foregroundStyle(done ? Theme.ink : Theme.pink.mixed(.white, 0.5))
                            .shadow(color: done ? .clear : Theme.pink.opacity(0.6), radius: 5)
                            .frame(maxWidth: .infinity, minHeight: 78)
                            .background(Slab(fill: done ? Theme.green : Theme.panelHi, radius: 14, drop: 4))
                    }
                    .disabled(done)
                }
            }
            .frame(maxWidth: .infinity)
            VStack(spacing: 12) {
                Text("RELEASE SEALS IN THE CORRECT ORDER").caption().multilineTextAlignment(.center)
                VStack(spacing: 6) {
                    ForEach(0..<6, id: \.self) { i in
                        Capsule().fill(i < progress ? Theme.green : Theme.panelHi).overlay(Capsule().strokeBorder(Theme.ink, lineWidth: Theme.line)).frame(height: 8)
                            .shadow(color: i < progress ? Theme.green.opacity(0.8) : .clear, radius: 4)
                    }
                }
                Text("\(progress)/6 RELEASED").font(Theme.font(13, .heavy)).foregroundStyle(progress > 0 ? Theme.green : Theme.snow.opacity(0.4))
            }
            .frame(width: 170)
        }
    }

    private func press(_ g: String) {
        Sound.play(.key)
        if ship.bomb.glyphAnswer[progress] == g {
            progress += 1
            if progress == 6 { ship.solve(.reactor) }
        } else {
            progress = 0
            ship.strike()
        }
    }
}

// MARK: - 4 · Shields: hex priming

private struct ShieldPuzzle: View {
    let ship: Ship
    @State private var on: Set<Int> = []

    var body: some View {
        HStack(spacing: 16) {
            HexFlower(lit: on) { n in on.formSymmetricDifference([n]); Sound.play(.toggle) }.frame(width: 250, height: 220)
            VStack(spacing: 14) {
              Text("STATUS LIGHTS").caption()
              HStack(spacing: 22) {
                  ForEach(0..<3, id: \.self) { i in
                      let c = ship.bomb.lights[i].color
                      VStack(spacing: 6) {
                          Lamp(on: true, tint: c, size: 30)
                          Text(numerals[i]).caption()
                      }
                  }
              }
              Spacer(minLength: 0)
              Button("PRIME SHIELDS") {
                  if on == ship.bomb.shieldAnswer { ship.solve(.shields) } else { ship.strike(); on = [] }
              }
              .buttonStyle(KeyButton()).disabled(on.isEmpty)
            }
            .frame(maxWidth: .infinity, maxHeight: 220)
        }
    }
}

// MARK: - 5 · Navigation: star chart

private struct NavPuzzle: View {
    let ship: Ship

    var body: some View {
        let bomb = ship.bomb
        HStack(spacing: 16) {
            StarPattern(points: bomb.stars, turns: bomb.starTurns, noise: bomb.noise, star: 8, tint: Color(hex: 0xFFE6A8), glowing: true)
                .frame(width: 220, height: 204).padding(8)
                .background(ScreenGlass(radius: 10, tint: Theme.cyan))
            VStack(spacing: 12) {
              Text("IDENTIFY THE CONSTELLATION · LOCK DESTINATION").caption().multilineTextAlignment(.center)
              LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 10) {
                  ForEach(bomb.planets, id: \.self) { name in
                      Button { Sound.play(.key); name == bomb.planetAnswer ? ship.solve(.navigation) : ship.strike() } label: {
                          HStack(spacing: 8) {
                              ShadedPlanet(name: name).frame(width: 34, height: 34)
                              Text(name).font(Theme.font(15, .heavy)).foregroundStyle(Theme.snow)
                          }
                          .frame(maxWidth: .infinity, minHeight: 50)
                          .background(Slab(fill: Theme.panelHi, radius: 12, drop: 4))
                      }
                  }
              }
            }
            .frame(maxWidth: .infinity)
        }
    }
}
