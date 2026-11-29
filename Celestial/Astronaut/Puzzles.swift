import SwiftUI

/// Console window opened at a station. Ship clock keeps running underneath.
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
        let tint = module == nil ? Theme.red : Theme.amber
        ZStack {
            Theme.ink.opacity(0.55).ignoresSafeArea().onTapGesture { ship.open = nil }
            VStack(spacing: 8) {
                // Header is printed on the metal bezel.
                HStack(spacing: 10) {
                    IconChip(symbol: module?.icon ?? "circle.hexagongrid.fill", fill: tint, tint: Theme.ink, size: 34)
                    VStack(alignment: .leading, spacing: 0) {
                        Text(module.map { "\($0.room) CONSOLE" } ?? "CORE · SINGULARITY CHARGE").caption(Theme.ink.opacity(0.6))
                        Text(module?.title ?? "CHARGE STATUS").font(Theme.display(17)).foregroundStyle(Theme.ink)
                    }
                    Spacer()
                    Text(clock(ship.remaining)).font(Theme.font(14, .heavy)).monospacedDigit()
                        .foregroundStyle(ship.remaining < 60 ? Theme.red : Theme.ink)
                    Button { ship.open = nil } label: { IconChip(symbol: "xmark", fill: Theme.red, tint: Theme.snow, size: 34) }
                }
                .padding(.horizontal, 6)
                content
                    .foregroundStyle(.white)
                    .padding(10)
                    .background(ConsoleScreen())
            }
            .padding(.horizontal, 16).padding(.top, 12).padding(.bottom, 16)
            .background(Slab(fill: Theme.metal, radius: 26, line: 4, drop: 7))
            .overlay(alignment: .bottomLeading) { Screws() }
            .frame(maxWidth: 720)
            .padding(8)
        }
    }

    @ViewBuilder private var content: some View {
        switch module {
        case nil: CoreStatus(ship: ship)
        case let m? where ship.solved.contains(m):
            Label("LOCK SEALED", systemImage: "checkmark.seal.fill").font(Theme.font(18, .heavy)).foregroundStyle(Theme.green)
                .frame(maxWidth: .infinity, minHeight: 160)
        case .comms?: MorsePuzzle(ship: ship)
        case .electrical?: WirePuzzle(ship: ship)
        case .reactor?: GlyphPuzzle(ship: ship)
        case .shields?: ShieldPuzzle(ship: ship)
        case .navigation?: NavPuzzle(ship: ship)
        }
    }
}

/// Four cartoon screws in the casing corners.
private struct Screws: View {
    var body: some View {
        GeometryReader { g in
            ForEach(0..<4, id: \.self) { i in
                ZStack {
                    Circle().fill(Theme.paper2).overlay(Circle().strokeBorder(Theme.ink, lineWidth: 2))
                    Rectangle().fill(Theme.ink).frame(width: 6, height: 2).rotationEffect(.degrees(Double(i) * 35 + 20))
                }
                .frame(width: 10, height: 10)
                .position(x: i % 2 == 0 ? 9 : g.size.width - 9, y: i < 2 ? 9 : g.size.height - 9)
            }
        }
        .allowsHitTesting(false)
    }
}

/// Dark screen inset in the console casing, with faint scanlines.
private struct ConsoleScreen: View {
    var body: some View {
        RoundedRectangle(cornerRadius: 14)
            .fill(Theme.screen)
            .overlay {
                Canvas { ctx, size in
                    var lines = Path()
                    for y in stride(from: 0, through: size.height, by: 3) { lines.move(to: CGPoint(x: 0, y: y)); lines.addLine(to: CGPoint(x: size.width, y: y)) }
                    ctx.stroke(lines, with: .color(.white.opacity(0.035)), lineWidth: 1)
                }
                .clipShape(RoundedRectangle(cornerRadius: 14))
                .allowsHitTesting(false)
            }
            .overlay(RoundedRectangle(cornerRadius: 14).strokeBorder(Theme.ink, lineWidth: 4))
    }
}

private struct CoreStatus: View {
    let ship: Ship
    var body: some View {
        HStack(spacing: 18) {
            VStack(spacing: 14) {
                Text(clock(ship.remaining)).font(Theme.font(46, .black)).monospacedDigit().foregroundStyle(Theme.red).inked(2, drop: 3)
                StrikeLights(strikes: ship.strikes)
                Text("Each lock has a console in its room. Describe what you see; Mission Control holds the manual.")
                    .font(Theme.font(12, .semibold)).foregroundStyle(Theme.snow.opacity(0.6)).multilineTextAlignment(.center)
            }
            .frame(maxWidth: .infinity)
            VStack(spacing: 6) {
                ForEach(Module.allCases) { m in
                    let ok = ship.solved.contains(m)
                    HStack {
                        IconChip(symbol: m.icon, fill: ok ? Theme.green : Theme.panelHi, tint: ok ? Theme.ink : Theme.snow, size: 24)
                        Text(m.room).font(Theme.font(13, .heavy))
                        Spacer()
                        Text(ok ? "SEALED" : "ARMED").font(Theme.font(11, .black)).foregroundStyle(Theme.ink)
                            .padding(.horizontal, 7).padding(.vertical, 2)
                            .background(Capsule().fill(ok ? Theme.green : Theme.red)).overlay(Capsule().strokeBorder(Theme.ink, lineWidth: 2))
                    }
                    .padding(.horizontal, 8).padding(.vertical, 4)
                    .background(RoundedRectangle(cornerRadius: 10).fill(Theme.panel).overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(Theme.ink, lineWidth: 2)))
                }
            }
            .frame(maxWidth: .infinity)
        }
    }
}

// MARK: - 1 · Comms: stellar morse

private struct MorsePuzzle: View {
    @Environment(Mission.self) private var mission
    let ship: Ship
    @State private var entry = ""
    @State private var alignWarning = false
    @FocusState private var typing: Bool
    private var codes: [String] { ship.bomb.wordCodes }

    var body: some View {
        HStack(alignment: .top, spacing: 16) {
            VStack(alignment: .leading, spacing: 12) {
              HStack {
                  Text("INCOMING TRANSMISSION").caption()
                  Spacer()
                  Lamp(codes: codes)
              }
              Flow(spacing: 8, lineSpacing: 8) {
                  ForEach(Array(codes.enumerated()), id: \.offset) { i, code in
                      VStack(spacing: 6) {
                          MorseGlyphs(code: code, unit: 11)
                          Text("\(i + 1)").caption()
                      }
                      .padding(10)
                      .background(RoundedRectangle(cornerRadius: 10).fill(Theme.panel).overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(Theme.ink, lineWidth: 2.5)))
                  }
              }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            VStack(spacing: 8) {
              TextField("", text: $entry, prompt: Text("DECODED WORD").foregroundStyle(Theme.ink.opacity(0.35)))
                  .font(Theme.font(22, .bold)).multilineTextAlignment(.center).codeField()
                  .focused($typing)
                  .submitLabel(.send)
                  .onSubmit { transmit(fromKeyboard: true) }
                  .onChange(of: entry) { _, newValue in
                      let clean = String(newValue.uppercased().filter { $0.isASCII && $0.isLetter }.prefix(10))
                      if clean != entry { entry = clean }
                  }
                  .foregroundStyle(Theme.ink)
                  .padding(10).background(RoundedRectangle(cornerRadius: 12).fill(Theme.paper).overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(Theme.ink, lineWidth: 3)))
              CommsAlignmentBox(highlightError: alignWarning)
              Button("TRANSMIT") { transmit(fromKeyboard: false) }
                  .buttonStyle(ChunkyButton(tint: mission.phonesAligned ? Theme.green : Theme.amber))
                  .disabled(entry.isEmpty)
            }
            .frame(width: 242)
        }
        .onChange(of: mission.phonesAligned) { _, aligned in
            if aligned { alignWarning = false }
        }
    }

    private func transmit(fromKeyboard: Bool = false) {
        let guess = entry.uppercased().filter { $0.isASCII && $0.isLetter }
        guard !guess.isEmpty else { return }
        guard mission.phonesAligned else {
            Sound.play(.alarm)
            withAnimation(.snappy(duration: 0.2)) { alignWarning = true }
            return
        }
        alignWarning = false
        typing = false
        // Defer view-destroying state mutation out of UITextField's synchronous textFieldShouldReturn:
        // callback so UIKit cleanly unwinds focus before MorsePuzzle unmounts!
        let applyResult = {
            if guess == ship.bomb.word {
                ship.solve(.comms)
            } else {
                entry = ""
                ship.strike()
            }
        }
        if fromKeyboard {
            DispatchQueue.main.async(execute: applyResult)
        } else {
            applyResult()
        }
    }
}

/// Live horizontal phone-to-phone line-of-sight readout (±20° required on both devices).
struct CommsAlignmentBox: View {
    @Environment(Mission.self) private var mission
    var highlightError = false
    var onPaper = false

    var body: some View {
        let aligned = mission.phonesAligned
        let border = highlightError && !aligned ? Theme.red : Theme.ink
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 5) {
                Image(systemName: aligned ? "dot.radiowaves.left.and.right" : "antenna.radiowaves.left.and.right.slash")
                    .font(.system(size: 11, weight: .black))
                    .foregroundStyle(aligned ? Theme.green : highlightError ? Theme.red : Theme.amber)
                Text(aligned ? "BEAM LOCKED" : highlightError ? "POINT PHONES ROUGHLY TOGETHER" : "AIM PHONES ROUGHLY TOGETHER")
                    .font(Theme.font(10, .black))
                    .foregroundStyle(aligned ? Theme.green : highlightError ? Theme.red : Theme.amber)
                    .lineLimit(1).minimumScaleFactor(0.75)
            }
            beamRow(label: "YOU", deg: mission.localAzimuth, ok: mission.localPhoneAligned || (aligned && mission.localAzimuth == nil))
            beamRow(label: "PARTNER", deg: mission.peerAzimuth, ok: mission.peerPhoneAligned || (aligned && mission.peerAzimuth == nil))
        }
        .padding(.horizontal, 9).padding(.vertical, 6)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            RoundedRectangle(cornerRadius: 10)
                .fill(onPaper ? Theme.ink.opacity(0.88) : Theme.panel)
                .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(border, lineWidth: highlightError && !aligned ? 3 : 2))
        )
    }

    private func beamRow(label: String, deg: Double?, ok: Bool) -> some View {
        let status: String = if !mission.sensorRanging {
            ok ? "READY (DEBUG)" : "UNALIGNED (DEBUG)"
        } else if let d = deg {
            ok ? String(format: "LOCKED %+.0f°", d) : String(format: "%+.0f° · TURN %@", d, d > 0 ? "RIGHT" : "LEFT")
        } else if ok {
            "LOCKED VIA PARTNER"
        } else {
            "TILT PHONES UPRIGHT"
        }
        return HStack(spacing: 4) {
            Circle().fill(ok ? Theme.green : deg != nil ? Theme.amber : Theme.red).frame(width: 7, height: 7)
            Text(label).font(Theme.font(9, .heavy)).foregroundStyle(Theme.snow.opacity(0.6))
            Spacer(minLength: 2)
            Text(status).font(Theme.font(9, .black)).monospacedDigit()
                .foregroundStyle(ok ? Theme.green : deg != nil ? Theme.amber : Theme.red)
        }
    }
}

/// Blinks the transmission on loop (dot = 1 unit, dash = 3, gaps 1 / 3 / 7).
private struct Lamp: View {
    private static let unit = 0.22
    private let spans: [(Bool, Double)]
    private let cycle: Double

    init(codes: [String]) {
        var s: [(Bool, Double)] = []
        for c in codes {
            for ch in c { s += [(true, ch == "." ? 1 : 3), (false, 1)] }
            s.append((false, 2))
        }
        s.append((false, 4))
        spans = s
        cycle = max(s.reduce(0) { $0 + $1.1 } * Self.unit, Self.unit)
    }

    var body: some View {
        TimelineView(.periodic(from: Date(timeIntervalSinceReferenceDate: 0), by: Self.unit * 0.5)) { tl in
            let on = isOn(at: tl.date.timeIntervalSinceReferenceDate)
            Circle().fill(on ? Theme.amber : Theme.panelHi).overlay(Circle().strokeBorder(Theme.ink, lineWidth: 2.5)).frame(width: 22, height: 22)
        }
    }

    private func isOn(at t: Double) -> Bool {
        var x = t.truncatingRemainder(dividingBy: cycle) / Self.unit
        if x < 0 { x += cycle / Self.unit }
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
                Button("RESET") { links = [:] }.buttonStyle(ChunkyButton(tint: Theme.metal))
                Button("SEAL PANEL") {
                    if (0..<3).allSatisfy({ links[$0] == bomb.wiring[$0] }) { ship.solve(.electrical) } else { ship.strike(); links = [:] }
                }
                .buttonStyle(ChunkyButton()).disabled(links.count < 3)
            }
            .frame(width: 180, height: 220)
        }
    }

    private func cable(_ ctx: GraphicsContext, _ a: CGPoint, _ b: CGPoint, _ c: Color) {
        var p = Path()
        p.move(to: a)
        p.addCurve(to: b, control1: CGPoint(x: a.x + 90, y: a.y), control2: CGPoint(x: b.x - 90, y: b.y))
        ctx.stroke(p, with: .color(Theme.ink), style: StrokeStyle(lineWidth: 15, lineCap: .round))
        ctx.stroke(p, with: .color(c), style: StrokeStyle(lineWidth: 9, lineCap: .round))
        ctx.stroke(p.offsetBy(dx: 0, dy: -2), with: .color(.white.opacity(0.35)), style: StrokeStyle(lineWidth: 2.5, lineCap: .round))
    }
}

private struct Plug: View {
    let wire: Wire, left: Bool
    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 7).fill(wire.color.color).frame(width: 42, height: 24)
                .overlay(RoundedRectangle(cornerRadius: 7).strokeBorder(Theme.ink, lineWidth: 3))
            Text(labels[wire.label]).font(Theme.font(14, .black)).foregroundStyle(Theme.ink)
                .frame(width: 28, height: 28).background(Circle().fill(Theme.paper))
                .overlay(Circle().strokeBorder(Theme.ink, lineWidth: 2.5))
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
                            .foregroundStyle(done ? Theme.ink : Theme.snow)
                            .frame(maxWidth: .infinity, minHeight: 78)
                            .background(Slab(fill: done ? Theme.green : Theme.panelHi, radius: 14, line: 3, drop: 4))
                    }
                    .disabled(done)
                }
            }
            .frame(maxWidth: .infinity)
            VStack(spacing: 12) {
                Text("RELEASE SEALS IN THE CORRECT ORDER").caption().multilineTextAlignment(.center)
                VStack(spacing: 6) {
                    ForEach(0..<6, id: \.self) { i in
                        Capsule().fill(i < progress ? Theme.green : Theme.panelHi).overlay(Capsule().strokeBorder(Theme.ink, lineWidth: 2)).frame(height: 10)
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
                          Circle().fill(c).overlay(Circle().strokeBorder(Theme.ink, lineWidth: 3)).frame(width: 32, height: 32)
                          Text(numerals[i]).caption()
                      }
                  }
              }
              Spacer(minLength: 0)
              Button("PRIME SHIELDS") {
                  if on == ship.bomb.shieldAnswer { ship.solve(.shields) } else { ship.strike(); on = [] }
              }
              .buttonStyle(ChunkyButton()).disabled(on.isEmpty)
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
            StarPattern(points: bomb.stars, turns: bomb.starTurns, noise: bomb.noise, star: 8)
                .frame(width: 220, height: 204).padding(8)
                .background(RoundedRectangle(cornerRadius: 14).fill(Theme.bg2).overlay(RoundedRectangle(cornerRadius: 14).strokeBorder(Theme.ink, lineWidth: 3)))
            VStack(spacing: 12) {
              Text("IDENTIFY THE CONSTELLATION · LOCK DESTINATION").caption().multilineTextAlignment(.center)
              LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 10) {
                  ForEach(bomb.planets, id: \.self) { name in
                      Button { Sound.play(.key); name == bomb.planetAnswer ? ship.solve(.navigation) : ship.strike() } label: {
                          HStack(spacing: 8) {
                              Sprite.planet(name).resizable().scaledToFit().frame(width: 34, height: 34)
                              Text(name).font(Theme.font(14, .black)).foregroundStyle(Theme.snow)
                          }
                          .frame(maxWidth: .infinity, minHeight: 50)
                          .background(Slab(fill: Theme.panelHi, radius: 12, line: 3, drop: 4))
                      }
                  }
              }
            }
            .frame(maxWidth: .infinity)
        }
    }
}
