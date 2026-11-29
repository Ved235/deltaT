import SwiftUI

struct ControlView: View {
    @Environment(Mission.self) private var mission
    let manual: Manual
    @State private var query = ""
    @State private var tilt = Tilt()

    private var results: [Page] {
        let q = query.lowercased().trimmingCharacters(in: .whitespaces)
        return q.isEmpty ? manual.pages : manual.pages.filter { $0.searchText.contains(q) }
    }

    var body: some View {
        ZStack {
            ControlRoom()
            VStack(spacing: 10) {
                Intercom(status: mission.remote)
                RangePanel(role: .control)
                HStack(spacing: 8) {
                    Image(systemName: "magnifyingglass").font(.system(size: 14, weight: .semibold)).foregroundStyle(Theme.cyan).glow(Theme.cyan, 3)
                    TextField("", text: $query, prompt: Text("Search the manual").foregroundStyle(Theme.snow.opacity(0.3)))
                        .font(Theme.font(15, .medium)).foregroundStyle(Theme.snow).tint(Theme.cyan).autocorrectionDisabled()
                    if !query.isEmpty {
                        Button { query = "" } label: { Image(systemName: "xmark.circle.fill").foregroundStyle(Theme.snow.opacity(0.5)) }
                    }
                }
                .padding(10)
                .background(ScreenGlass(radius: 10, tint: Theme.cyan))
                ScrollView(.horizontal) {
                    HStack(spacing: 6) {
                        ForEach(results) { p in ChapterTab(page: p, selected: p.id == mission.page) { mission.page = p.id } }
                    }
                    .padding(.vertical, 4).padding(.horizontal, 2)
                }
                .scrollIndicators(.hidden)
                if let page = manual.pages[safe: mission.page] {
                    ManualCard(page: page, tilt: tilt).id(page.id).transition(.asymmetric(insertion: .move(edge: .trailing), removal: .opacity))
                }
            }
            .padding(.horizontal, 14)
            if mission.remote.phase != .playing { EndScreen(status: mission.remote) }
        }
        .foregroundStyle(Theme.snow)
        .environment(mission.glitch)
        .animation(.snappy, value: mission.page)
        .animation(.easeInOut, value: mission.remote.phase)
        .onChange(of: query) { if let first = results.first, !results.contains(where: { $0.id == mission.page }) { mission.page = first.id } }
        .onAppear { tilt.start() }
        .onDisappear { tilt.stop() }
        .onChange(of: mission.remote.strikes) { Sound.play(.strike) }
        .onChange(of: mission.remote.solved.count) { Sound.play(.seal) }
        .onChange(of: mission.remote.phase) { _, p in if p != .playing { Sound.play(p == .won ? .win : .lose) } }
        .onChange(of: mission.page) { Sound.play(.page) }
        .sensoryFeedback(.error, trigger: mission.remote.strikes)
        .sensoryFeedback(.success, trigger: mission.remote.solved.count)
    }
}

// MARK: - Intercom

/// Wall intercom linked to the ship: the glowing clocks are the brightest thing in the room.
private struct Intercom: View {
    let status: Status
    var body: some View {
        let low = status.remaining < 60
        HStack(spacing: 10) {
            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 5) {
                    PhaseAnimator([false, true]) { on in Lamp(on: on, tint: Theme.green, size: 7) } animation: { _ in .easeInOut(duration: 0.9) }
                    Text("INTERCOM · LINK TO CELESTIAL").caption(Theme.cyan.opacity(0.7))
                    Spacer(minLength: 0)
                }
                HStack(alignment: .center, spacing: 12) {
                    VStack(alignment: .leading, spacing: 0) {
                        Text("SHIP CLOCK").font(Theme.font(9, .heavy)).kerning(1).foregroundStyle(Theme.amber.opacity(0.6))
                        GlowClock(text: clock(status.remaining), tint: low ? Theme.red : Theme.amber, size: 32)
                    }
                    VStack(alignment: .leading, spacing: 2) {
                        Text("EARTH").font(Theme.font(9, .heavy)).kerning(1).foregroundStyle(Theme.cyan.opacity(0.6))
                        GlowClock(text: "+" + clock(status.earth), tint: Theme.cyan, size: 13)
                        Text("γ").font(Theme.font(9, .heavy)).foregroundStyle(Theme.pink.opacity(0.6))
                        GlowClock(text: String(format: "%.2f", status.gamma), tint: Theme.pink, size: 13)
                    }
                }
                HStack(spacing: 8) {
                    StrikeLights(strikes: status.strikes, size: 18)
                    LockLights(solved: status.solved, size: 20, spacing: 3)
                }
            }
            .padding(8)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(ScreenGlass(radius: 8, tint: Theme.amber))
        }
        .padding(.leading, 48)
        .overlay(alignment: .leading) { SpeakerGrille().frame(width: 38) }      // matches the display's height
        .padding(8)
        .background(Slab(fill: Color(hex: 0x1A202D), radius: 12, drop: 6))
    }
}

/// Mission Control at night: a dark wall, a long observation window, dim monitors,
/// and one warm desk lamp pooling light where the manual sits.
private struct ControlRoom: View {
    var body: some View {
        TimelineView(.animation(minimumInterval: 1 / 15)) { tl in
            let t = tl.date.timeIntervalSinceReferenceDate
            Canvas { ctx, size in
                let w = size.width, h = size.height, full = Path(CGRect(origin: .zero, size: size))
                ctx.fill(full, with: .linearGradient(Gradient(colors: [Color(hex: 0x0B0F18), Color(hex: 0x07090E), Color(hex: 0x0D0B09)]),
                                                     startPoint: .zero, endPoint: CGPoint(x: 0, y: h)))
                // Observation window strip
                let win = CGRect(x: 0, y: h * 0.015, width: w, height: h * 0.13)
                ctx.fill(Path(win), with: .linearGradient(Gradient(colors: [Color(hex: 0x0A1226), Color(hex: 0x03050A)]), startPoint: CGPoint(x: 0, y: win.minY), endPoint: CGPoint(x: 0, y: win.maxY)))
                var rng = SeededRNG(state: 21)
                for i in 0..<70 {
                    let p = CGPoint(x: .random(in: 0...1, using: &rng) * w, y: win.minY + .random(in: 0...1, using: &rng) * win.height)
                    let tw = 0.5 + 0.5 * abs(sin(t * 0.9 + Double(i)))
                    ctx.fill(Art.circle(p, .random(in: 0.4...1.1, using: &rng)), with: .color(Theme.snow.opacity(0.25 + 0.5 * tw)))
                }
                ctx.fill(Path(win), with: .radialGradient(Gradient(colors: [Theme.violet.opacity(0.18), .clear]), center: CGPoint(x: w * 0.75, y: win.midY), startRadius: 0, endRadius: w * 0.5))
                for k in 0...4 {
                    let x = w * CGFloat(k) / 4
                    let bar = CGRect(x: x - 5, y: win.minY, width: 10, height: win.height)
                    ctx.fill(Path(bar), with: .linearGradient(Gradient(colors: [Color(hex: 0x2A3244), Color(hex: 0x0C0F16)]), startPoint: CGPoint(x: bar.minX, y: 0), endPoint: CGPoint(x: bar.maxX, y: 0)))
                    ctx.stroke(Path(bar), with: .color(Theme.ink), lineWidth: 1)
                }
                ctx.stroke(Path(win), with: .color(Theme.ink), lineWidth: 1)
                ctx.fill(Path(CGRect(x: 0, y: win.maxY, width: w, height: 1)), with: .color(Theme.cyan.opacity(0.12)))
                // Wall seams
                for k in 1...3 {
                    let x = w * CGFloat(k) / 4
                    ctx.fill(Path(CGRect(x: x, y: win.maxY, width: 1, height: h)), with: .color(.black.opacity(0.6)))
                    ctx.fill(Path(CGRect(x: x + 1, y: win.maxY, width: 0.6, height: h)), with: .color(.white.opacity(0.03)))
                }
                // Warm desk lamp pooling over the manual
                var glow = ctx
                glow.blendMode = .plusLighter
                glow.fill(full, with: .radialGradient(Gradient(colors: [Color(hex: 0xFFB366).opacity(0.16), Color(hex: 0xFF8A3D).opacity(0.05), .clear]),
                                                      center: CGPoint(x: w * 0.42, y: h * 0.55), startRadius: 0, endRadius: h * 0.6))
                // Vignette
                ctx.fill(full, with: .radialGradient(Gradient(colors: [.clear, .black.opacity(0.65)]),
                                                     center: CGPoint(x: w / 2, y: h * 0.55), startRadius: h * 0.25, endRadius: h * 0.8))
            }
            .mangaTone(spacing: 5, strength: 0.9, lo: 0.01, hi: 0.11)
        }
        .ignoresSafeArea()
    }
}

// MARK: - Manual

/// Binder tab per chapter; each chapter keeps its own colour.
private struct ChapterTab: View {
    let page: Page, selected: Bool, action: () -> Void
    private var tint: Color { [Theme.amber, Theme.orange, Theme.amber, Theme.green, Theme.cyan, Theme.violet][page.id % 6] }

    var body: some View {
        Button(action: action) {
            HStack(spacing: 5) {
                Image(systemName: page.icon).font(.system(size: 12, weight: .semibold))
                Text(page.tag).font(Theme.font(13, .heavy))
            }
            .foregroundStyle(Theme.ink.opacity(selected ? 1 : 0.7))
            .padding(.horizontal, 12).padding(.vertical, 8)
            .background(Slab(fill: selected ? Theme.paper : Theme.paper2.mixed(.black, 0.35), radius: 8, drop: selected ? 4 : 1))
            .overlay(alignment: .top) {
                Rectangle().fill(tint).frame(height: 3).clipShape(RoundedRectangle(cornerRadius: 8)).padding(.horizontal, 1).padding(.top, 1)
            }
            .offset(y: selected ? 0 : 2)
            .padding(.bottom, 2)
        }
    }
}

/// Manual page on a clipboard; device tilt adds a little parallax.
private struct ManualCard: View {
    let page: Page
    let tilt: Tilt

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                HStack(spacing: 8) {
                    Text(page.tag).font(Theme.font(13, .heavy)).foregroundStyle(Theme.paper)
                        .padding(.horizontal, 7).padding(.vertical, 2)
                        .background(RoundedRectangle(cornerRadius: 3).fill(Theme.ink.opacity(0.85)))
                    Text(page.title).font(Theme.display(15)).foregroundStyle(Theme.ink).lineLimit(2).minimumScaleFactor(0.7)
                }
                Rectangle().fill(Theme.ink.opacity(0.5)).frame(height: Theme.line)
                ForEach(page.blocks.indices, id: \.self) { BlockView(block: page.blocks[$0]) }
            }
            .padding(.horizontal, 18).padding(.top, 26).padding(.bottom, 18)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .scrollIndicators(.hidden)
        .background {
            // Lamp falloff printed as screentone and hatching, the way a manga page shades paper.
            ZStack { LinearGradient(colors: [Theme.paper, Theme.paper2], startPoint: .top, endPoint: .bottom); LampLight() }
                .compositingGroup()
                .mangaTone(spacing: 4, strength: 0.85, lo: 0.36, hi: 0.66, ink: Color(hex: 0x2A2520))
        }
        .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 6, style: .continuous).strokeBorder(Theme.ink.opacity(0.9), lineWidth: Theme.line))
        .shadow(color: .black.opacity(0.75), radius: 14, y: 8)
        .overlay(alignment: .top) { Clip().offset(y: -12) }
        .rotation3DEffect(.degrees(tilt.pitch * 4), axis: (x: 1, y: 0, z: 0), perspective: 0.4)
        .rotation3DEffect(.degrees(tilt.roll * 5), axis: (x: 0, y: 1, z: 0), perspective: 0.4)
        .padding(.top, 12).padding(.bottom, 8)
    }
}

/// Steel clipboard clamp at the top of the manual page.
private struct Clip: View {
    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 6)
                .fill(LinearGradient(colors: [Theme.metalHi, Theme.metal, Theme.metal.mixed(.black, 0.5)], startPoint: .top, endPoint: .bottom))
                .overlay(RoundedRectangle(cornerRadius: 6).inset(by: 1.2).stroke(.white.opacity(0.5), lineWidth: 0.6))
                .overlay(RoundedRectangle(cornerRadius: 6).strokeBorder(Theme.ink, lineWidth: Theme.line))
                .frame(width: 110, height: 26)
            Capsule().fill(Theme.ink.opacity(0.8)).frame(width: 40, height: 6).offset(y: -2)
        }
        .shadow(color: .black.opacity(0.6), radius: 4, y: 3)
    }
}

/// The desk lamp on the page: bright warm pool near the top, falling off into shadow at the edges.
private struct LampLight: View {
    var body: some View {
        ZStack {
            RadialGradient(colors: [Color(hex: 0xFFC27A).opacity(0.10), .clear], center: UnitPoint(x: 0.45, y: 0.12), startRadius: 0, endRadius: 380)
            RadialGradient(stops: [.init(color: .clear, location: 0.35), .init(color: .black.opacity(0.18), location: 0.75), .init(color: .black.opacity(0.42), location: 1)],
                           center: UnitPoint(x: 0.45, y: 0.2), startRadius: 0, endRadius: 560)
        }
    }
}

private struct BlockView: View {
    let block: Block
    var body: some View {
        switch block {
        case .text(let toks):
            Flow(spacing: 5, lineSpacing: 5) { ForEach(toks) { TokView(tok: $0) } }
        case .grid(let header, let cols, let toks):
            let columns = Array(repeating: GridItem(.flexible(), spacing: 6), count: cols)
            LazyVGrid(columns: columns, spacing: 6) {
                ForEach(header.indices, id: \.self) { Text(header[$0]).caption(Theme.ink.opacity(0.55)) }
                ForEach(toks) { TokView(tok: $0).frame(maxWidth: .infinity, minHeight: 34).cell() }
            }
        case .cards(let cards):
            LazyVGrid(columns: [GridItem(.flexible(), spacing: 10), GridItem(.flexible())], spacing: 10) {
                ForEach(cards.indices, id: \.self) { i in
                    VStack(spacing: 6) { ForEach(cards[i]) { TokView(tok: $0) } }.frame(maxWidth: .infinity).cell()
                }
            }
        case .hexKey:
            HexFlower(numbered: true).frame(height: 170).allowsHitTesting(false)
        }
    }
}

/// One manual token. While glitched it is replaced by flickering noise of the same footprint.
private struct TokView: View {
    @Environment(GlitchField.self) private var field
    let tok: Tok

    var body: some View {
        if field.glitched.contains(tok.id) {
            let seed = UInt64(tok.id) &* 0x9E37_79B9_7F4A_7C15 &+ field.frame
            TokContent(kind: tok.kind).hidden()                  // keeps the layout from jumping
                .overlay { Chroma(kind: tok.kind, seed: seed).frame(maxWidth: .infinity, maxHeight: .infinity).padding(.horizontal, -2).clipped() }
                .accessibilityHidden(true)
        } else {
            TokContent(kind: tok.kind)
        }
    }
}

private struct TokContent: View {
    let kind: Tok.Kind

    var body: some View {
        switch kind {
        case .word(let w, let c?):
            Text(w).font(Theme.font(13, .heavy)).foregroundStyle(Theme.ink).lineLimit(1)
                .padding(.horizontal, 6).padding(.vertical, 1)
                .background(Capsule().fill(c)).overlay(Capsule().strokeBorder(Theme.ink, lineWidth: Theme.line))
        case .word(let w, nil):
            Text(w).font(.system(size: 16, weight: .regular, design: .serif)).foregroundStyle(Theme.ink).lineLimit(1)
        case .glyph(let n, let s):
            VStack(spacing: 4) {
                Image(systemName: s).font(.system(size: 26, weight: .bold)).foregroundStyle(Theme.ink)
                Text("\(n)").font(Theme.font(12, .heavy)).foregroundStyle(Theme.ink.opacity(0.55))
            }
            .padding(.vertical, 6)
        case .morse(let l, let code):
            HStack(spacing: 10) {
                Text(String(l)).font(Theme.font(19, .heavy)).foregroundStyle(Theme.ink).frame(width: 20)
                MorseGlyphs(code: code, unit: 7, tint: Theme.ink)
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 8)
        case .stars(let pts):
            StarPattern(points: pts, star: 6, tint: Theme.amber, line: Theme.ink.opacity(0.6)).frame(height: 96)
        case .swatch(let c):
            HStack(spacing: 6) {
                Circle().fill(c.color).overlay(Circle().strokeBorder(Theme.ink, lineWidth: Theme.line)).frame(width: 14, height: 14)
                Text(c.name).font(Theme.font(11, .heavy)).foregroundStyle(Theme.ink)
            }
        case .planet(let p):
            HStack(spacing: 6) {
                Image(systemName: "arrow.right").font(.system(size: 13, weight: .black)).foregroundStyle(Theme.ink)
                Sprite.planet(p).resizable().scaledToFit().frame(width: 26, height: 26)
                Text(p).font(Theme.font(15, .heavy)).foregroundStyle(Theme.ink).lineLimit(1)
            }
        }
    }
}

/// Corrupted stand-in for a token: same shape, unreadable content, reseeded every glitch frame.
/// Drawn in a single `tint` so the RGB-split copies can be coloured independently.
private struct TokNoise: View {
    let kind: Tok.Kind
    let seed: UInt64
    let tint: Color
    private static let chars = Array("#$%&@*+=?!/\\<>[]{}|~^_01")
    private static let symbols = ["questionmark.square.dashed", "exclamationmark.triangle", "square.slash", "waveform.path",
                                  "xmark.square", "rectangle.dashed", "circle.dotted", "barcode"]

    var body: some View {
        var rng = SeededRNG(state: seed)
        // Length flickers around the original and colour is neutral, so neither leaks the hidden word.
        func garble(_ count: Int, vary: Bool = true) -> String {
            let n = vary ? max(1, count + Int.random(in: -2...1, using: &rng)) : count
            return String((0..<n).map { _ in Self.chars.randomElement(using: &rng)! })
        }
        return Group {
            switch kind {
            case .word(let w, _):
                Text(garble(w.count)).font(Theme.font(15, .heavy)).foregroundStyle(tint).lineLimit(1).fixedSize()
            case .glyph:
                VStack(spacing: 4) {
                    Image(systemName: Self.symbols.randomElement(using: &rng)!).font(.system(size: 26, weight: .bold)).foregroundStyle(tint)
                    Text(garble(2, vary: false)).font(Theme.font(12, .heavy)).foregroundStyle(tint)
                }
            case .morse:
                HStack(spacing: 10) {
                    Text(garble(1, vary: false)).font(Theme.font(19, .heavy)).foregroundStyle(tint).frame(width: 20)
                    MorseGlyphs(code: String((0..<Int.random(in: 1...5, using: &rng)).map { _ in Bool.random(using: &rng) ? "." : "-" }),
                                unit: 7, tint: tint)
                    Spacer(minLength: 0)
                }
                .padding(.horizontal, 8)
            case .stars(let pts):
                StarPattern(points: pts.map { _ in CGPoint(x: .random(in: 0.1...0.9, using: &rng), y: .random(in: 0.1...0.9, using: &rng)) },
                            star: 6, tint: tint, line: tint.opacity(0.6))
            case .swatch(let c):
                HStack(spacing: 6) {
                    Circle().fill(tint.opacity(0.5)).frame(width: 14, height: 14)
                    Text(garble(c.name.count)).font(Theme.font(11, .heavy)).foregroundStyle(tint)
                }
            case .planet(let p):
                HStack(spacing: 6) {
                    Circle().fill(tint.opacity(0.4)).frame(width: 26, height: 26)
                    Text(garble(p.count + 2)).font(Theme.font(15, .heavy)).foregroundStyle(tint).lineLimit(1).fixedSize()
                }
            }
        }
    }
}

/// RGB-split, jitter and flicker: the "signal decay" look for glitched tokens, printed on paper.
private struct Chroma: View {
    let kind: Tok.Kind
    let seed: UInt64

    var body: some View {
        var rng = SeededRNG(state: seed ^ 0x5DEE_CE66_D1CE_4E5B)
        let split = CGFloat.random(in: 1.5...3.5, using: &rng)
        let jitter = CGSize(width: .random(in: -2.5...2.5, using: &rng), height: .random(in: -1...1, using: &rng))
        let flicker = Double.random(in: 0.65...1, using: &rng)
        let slice = CGFloat.random(in: 0.2...0.8, using: &rng)
        return ZStack {
            TokNoise(kind: kind, seed: seed, tint: Theme.pink).offset(x: -split).opacity(0.85)
            TokNoise(kind: kind, seed: seed, tint: Theme.cyan).offset(x: split).opacity(0.85)
            TokNoise(kind: kind, seed: seed, tint: Theme.ink).opacity(flicker)
        }
        .overlay {
            GeometryReader { g in
                Rectangle().fill(Theme.ink.opacity(0.75)).frame(height: 2).offset(y: g.size.height * slice)
            }
        }
        .compositingGroup()
        .offset(jitter)
    }
}

private extension View {
    func cell() -> some View {
        padding(6).background(RoundedRectangle(cornerRadius: 10).fill(Theme.paper2))
            .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(Theme.ink, lineWidth: Theme.line))
    }
}
