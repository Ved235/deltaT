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
            SpaceBackdrop(drift: 1 / mission.remote.rate)
            VStack(spacing: 10) {
                Telemetry(status: mission.remote)
                RangePanel()
                HStack(spacing: 8) {
                    Image(systemName: "magnifyingglass").font(.system(size: 15, weight: .heavy)).foregroundStyle(Theme.ink)
                    TextField("", text: $query, prompt: Text("Search the manual").foregroundStyle(Theme.ink.opacity(0.4)))
                        .font(Theme.font(15, .semibold)).foregroundStyle(Theme.ink).autocorrectionDisabled()
                    if !query.isEmpty {
                        Button { query = "" } label: { Image(systemName: "xmark.circle.fill").foregroundStyle(Theme.ink.opacity(0.5)) }
                    }
                }
                .chunk(Theme.paper, radius: 14, padding: 10)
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

// MARK: - Telemetry header

private struct Telemetry: View {
    let status: Status
    var body: some View {
        HStack(spacing: 12) {
            ShipBadge(flame: min(1, max(0, 1 - status.rate) * 2) * 0.8 + 0.2).frame(width: 62, height: 86)
            VStack(alignment: .leading, spacing: 5) {
                Text("MISSION CONTROL · TRACKING CELESTIAL").caption(Theme.cyan)
                HStack(alignment: .firstTextBaseline, spacing: 10) {
                    Text(clock(status.remaining)).font(Theme.font(30, .black)).monospacedDigit()
                        .foregroundStyle(status.remaining < 60 ? Theme.red : Theme.amber).inked(1.5, drop: 2.5)
                    Text(String(format: "CLOCK ×%.2f", status.rate)).font(Theme.font(13, .black)).foregroundStyle(Theme.snow.opacity(0.75))
                }
                HStack(spacing: 8) {
                    StrikeLights(strikes: status.strikes, size: 22)
                    LockLights(solved: status.solved, size: 24, spacing: 3)
                }
            }
            Spacer(minLength: 0)
        }
        .chunk(padding: 10)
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
                Image(systemName: page.icon).font(.system(size: 12, weight: .black))
                Text(page.tag).font(Theme.font(13, .black))
            }
            .foregroundStyle(Theme.ink)
            .padding(.horizontal, 12).padding(.vertical, 8)
            .background(Slab(fill: selected ? tint : Theme.paper2, radius: 11, line: 2.5, drop: selected ? 2 : 4))
            .offset(y: selected ? 2 : 0)
            .padding(.bottom, 4)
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
                    Text(page.tag).font(Theme.font(13, .black)).foregroundStyle(Theme.ink)
                        .padding(.horizontal, 8).padding(.vertical, 3)
                        .background(Capsule().fill(Theme.amber)).overlay(Capsule().strokeBorder(Theme.ink, lineWidth: 2))
                    Text(page.title).font(Theme.display(17)).foregroundStyle(Theme.ink).lineLimit(2).minimumScaleFactor(0.7)
                }
                Rectangle().fill(Theme.ink.opacity(0.15)).frame(height: 2)
                ForEach(page.blocks.indices, id: \.self) { BlockView(block: page.blocks[$0]) }
            }
            .padding(.horizontal, 18).padding(.top, 26).padding(.bottom, 18)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .scrollIndicators(.hidden)
        .background(PaperSheet())
        .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
        .background(Slab(fill: Theme.paper, radius: 20, line: 3.5, drop: 6))
        .overlay(alignment: .top) { Clip().offset(y: -12) }
        .rotation3DEffect(.degrees(tilt.pitch * 4), axis: (x: 1, y: 0, z: 0), perspective: 0.4)
        .rotation3DEffect(.degrees(tilt.roll * 5), axis: (x: 0, y: 1, z: 0), perspective: 0.4)
        .padding(.top, 12).padding(.bottom, 8)
    }
}

/// Manual paper: a warm desk-lamp pool near the top, falling off toward the edges, with the falloff
/// printed as manga screentone and hatching (`Manga.metal`) so the page reads as printed paper.
private struct PaperSheet: View {
    var body: some View {
        ZStack {
            LinearGradient(colors: [Theme.paper, Theme.paper2], startPoint: .top, endPoint: .bottom)
            RadialGradient(colors: [Color(hex: 0xFFC27A).opacity(0.10), .clear], center: UnitPoint(x: 0.45, y: 0.12), startRadius: 0, endRadius: 380)
            RadialGradient(stops: [.init(color: .clear, location: 0.35), .init(color: .black.opacity(0.18), location: 0.75), .init(color: .black.opacity(0.42), location: 1)],
                           center: UnitPoint(x: 0.45, y: 0.2), startRadius: 0, endRadius: 560)
        }
        .compositingGroup()
        .mangaTone(spacing: 4, strength: 0.85, lo: 0.36, hi: 0.66, ink: Color(hex: 0x2A2520))
        .allowsHitTesting(false)
    }
}

/// Clipboard clamp at the top of the manual page.
private struct Clip: View {
    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 9).fill(Theme.metal).overlay(RoundedRectangle(cornerRadius: 9).strokeBorder(Theme.ink, lineWidth: 3))
                .frame(width: 120, height: 30)
            Capsule().fill(Theme.ink.opacity(0.7)).frame(width: 46, height: 8).offset(y: -2)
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
            Text(w).font(Theme.font(13, .black)).foregroundStyle(Theme.ink).lineLimit(1)
                .padding(.horizontal, 6).padding(.vertical, 1)
                .background(Capsule().fill(c)).overlay(Capsule().strokeBorder(Theme.ink, lineWidth: 2))
        case .word(let w, nil):
            Text(w).font(Theme.font(16, .medium)).foregroundStyle(Theme.ink).lineLimit(1)
        case .glyph(let n, let s):
            VStack(spacing: 4) {
                Image(systemName: s).font(.system(size: 26, weight: .bold)).foregroundStyle(Theme.ink)
                Text("\(n)").font(Theme.font(12, .black)).foregroundStyle(Theme.ink.opacity(0.55))
            }
            .padding(.vertical, 6)
        case .morse(let l, let code):
            HStack(spacing: 10) {
                Text(String(l)).font(Theme.font(19, .black)).foregroundStyle(Theme.ink).frame(width: 20)
                MorseGlyphs(code: code, unit: 7, tint: Theme.ink)
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 8)
        case .stars(let pts):
            StarPattern(points: pts, star: 6, tint: Theme.amber, line: Theme.ink.opacity(0.6)).frame(height: 96)
        case .swatch(let c):
            HStack(spacing: 6) {
                Circle().fill(c.color).overlay(Circle().strokeBorder(Theme.ink, lineWidth: 2)).frame(width: 14, height: 14)
                Text(c.name).font(Theme.font(11, .black)).foregroundStyle(Theme.ink)
            }
        case .planet(let p):
            HStack(spacing: 6) {
                Image(systemName: "arrow.right").font(.system(size: 13, weight: .black)).foregroundStyle(Theme.ink)
                Sprite.planet(p).resizable().scaledToFit().frame(width: 26, height: 26)
                Text(p).font(Theme.font(15, .black)).foregroundStyle(Theme.ink).lineLimit(1)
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
                    Text(garble(2, vary: false)).font(Theme.font(12, .black)).foregroundStyle(tint)
                }
            case .morse:
                HStack(spacing: 10) {
                    Text(garble(1, vary: false)).font(Theme.font(19, .black)).foregroundStyle(tint).frame(width: 20)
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
                    Text(garble(c.name.count)).font(Theme.font(11, .black)).foregroundStyle(tint)
                }
            case .planet(let p):
                HStack(spacing: 6) {
                    Circle().fill(tint.opacity(0.4)).frame(width: 26, height: 26)
                    Text(garble(p.count + 2)).font(Theme.font(15, .black)).foregroundStyle(tint).lineLimit(1).fixedSize()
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
            .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(Theme.ink, lineWidth: 2))
    }
}
