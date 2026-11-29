import SwiftUI

/// CELESTIAL's art direction: flat cartoon sci-fi. Saturated toy colours, thick ink outlines,
/// hard (unblurred) drop shadows, chunky rounded type. No neon glows or glass gradients.
enum Theme {
    // Space, hull and surfaces
    static let bg = Color(hex: 0x0E1230)          // deep space navy
    static let bg2 = Color(hex: 0x1D1747)         // violet haze
    static let ink = Color(hex: 0x151827)         // every outline + text on light surfaces
    static let panel = Color(hex: 0x2A3356)       // UI panel fill
    static let panelHi = Color(hex: 0x3B4775)     // raised / secondary panel
    static let metal = Color(hex: 0xC9D2E6)       // console casing
    static let screen = Color(hex: 0x111833)      // console screen
    static let paper = Color(hex: 0xF6EEDC)       // Mission Control manual
    static let paper2 = Color(hex: 0xE8DCC2)
    static let snow = Color(hex: 0xF7F5FF)        // white text on dark
    // Accents
    static let red = Color(hex: 0xEF4B4B)
    static let amber = Color(hex: 0xFFC53D)
    static let green = Color(hex: 0x43D98C)
    static let cyan = Color(hex: 0x4CC9F0)
    static let violet = Color(hex: 0x9B7BFF)
    static let orange = Color(hex: 0xFF8A3D)
    static let pink = Color(hex: 0xFF7EB6)

    /// Chunky rounded UI face.
    static func font(_ size: CGFloat, _ weight: Font.Weight = .bold) -> Font { .system(size: size, weight: weight, design: .rounded) }
    /// Kenney Future (CC0) display face for titles and buttons.
    static func display(_ size: CGFloat) -> Font { .custom("Kenney-Future", size: size) }
}

extension Color {
    init(hex: UInt32) {
        self.init(red: Double((hex >> 16) & 0xFF) / 255, green: Double((hex >> 8) & 0xFF) / 255, blue: Double(hex & 0xFF) / 255)
    }
}

/// Planet art (Kenney Planets, CC0): fixed per destination name, so both phones show the same sprite.
enum Sprite {
    static func planet(_ name: String) -> Image {
        Image("planet-\((Rulebook.planets.firstIndex(of: name) ?? 0) % 8)")
    }
}

// MARK: - Surfaces

/// Ink-outlined rounded slab with a hard drop shadow and a gloss line: the base of every panel.
struct Slab: View {
    var fill: Color = Theme.panel
    var radius: CGFloat = 18
    var line: CGFloat = 3
    var drop: CGFloat = 5
    var body: some View {
        let shape = RoundedRectangle(cornerRadius: radius, style: .continuous)
        shape.fill(fill)
            .overlay(alignment: .top) {
                Capsule().fill(.white.opacity(0.16)).frame(height: 3)
                    .padding(.horizontal, radius).padding(.top, line + 4)
            }
            .overlay(shape.strokeBorder(Theme.ink, lineWidth: line))
            .background(shape.fill(Theme.ink).offset(y: drop))
    }
}

extension View {
    func chunk(_ fill: Color = Theme.panel, radius: CGFloat = 18, padding: CGFloat = 14) -> some View {
        self.padding(padding).background(Slab(fill: fill, radius: radius)).padding(.bottom, 5)
    }

    /// Cartoon hard drop shadow (single pass instead of 5 stacked offscreen shadows).
    func inked(_ w: CGFloat = 2, drop: CGFloat = 3) -> some View {
        self.shadow(color: Theme.ink, radius: 0, x: 0, y: drop)
    }

    func caption(_ tint: Color = Theme.snow.opacity(0.6)) -> some View { font(Theme.font(11, .heavy)).foregroundStyle(tint).kerning(1.2) }

    func codeField() -> some View {
        #if os(iOS)
        return textInputAutocapitalization(.characters).autocorrectionDisabled().keyboardType(.asciiCapable)
        #else
        return autocorrectionDisabled()
        #endif
    }
}

/// Chunky toy key: coloured face on a darker lip; the face sinks onto the lip when pressed.
struct ChunkyButton: ButtonStyle {
    var tint: Color = Theme.amber
    var text: Color = Theme.ink
    var size: CGFloat = 15
    func makeBody(configuration: Configuration) -> some View { Face(configuration: configuration, tint: tint, text: text, size: size) }

    private struct Face: View {
        let configuration: Configuration, tint: Color, text: Color, size: CGFloat
        @Environment(\.isEnabled) private var enabled
        var body: some View {
            let down = configuration.isPressed && enabled, lip: CGFloat = 5
            let fill = enabled ? tint : Color(hex: 0x5A6385)
            let shape = RoundedRectangle(cornerRadius: 14, style: .continuous)
            configuration.label
                .font(Theme.display(size)).kerning(0.5)
                .foregroundStyle(enabled ? text : Theme.ink.opacity(0.55))
                .lineLimit(1).minimumScaleFactor(0.6)
                .frame(maxWidth: .infinity).padding(.vertical, 12).padding(.horizontal, 8)
                .background {
                    shape.fill(fill)
                        .overlay(alignment: .top) { Capsule().fill(.white.opacity(0.35)).frame(height: 3).padding(.horizontal, 12).padding(.top, 6) }
                        .overlay(shape.strokeBorder(Theme.ink, lineWidth: 3))
                }
                .offset(y: down ? lip : 0)
                .background {
                    shape.fill(fill).overlay(shape.fill(Theme.ink.opacity(0.4)))
                        .overlay(shape.strokeBorder(Theme.ink, lineWidth: 3)).offset(y: lip)
                }
                .padding(.bottom, lip)
                .animation(.snappy(duration: 0.08), value: down)
                .onChange(of: down) { _, d in if d { Sound.play(.key) } }
        }
    }
}

/// Round ink-outlined chip holding an SF Symbol.
struct IconChip: View {
    let symbol: String
    var fill: Color = Theme.panelHi
    var tint: Color = Theme.snow
    var size: CGFloat = 30
    var body: some View {
        Image(systemName: symbol).font(.system(size: size * 0.45, weight: .heavy))
            .foregroundStyle(tint)
            .frame(width: size, height: size)
            .background(Circle().fill(fill))
            .overlay(Circle().strokeBorder(Theme.ink, lineWidth: 2.5))
    }
}

/// Wrapping flow layout for manual words.
struct Flow: Layout {
    var spacing: CGFloat = 5, lineSpacing: CGFloat = 5

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        arrange(proposal.width ?? .infinity, subviews).size
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        for (i, p) in arrange(bounds.width, subviews).points.enumerated() {
            subviews[i].place(at: CGPoint(x: bounds.minX + p.x, y: bounds.minY + p.y), proposal: .unspecified)
        }
    }

    private func arrange(_ width: CGFloat, _ subviews: Subviews) -> (points: [CGPoint], size: CGSize) {
        var pts: [CGPoint] = [], x: CGFloat = 0, y: CGFloat = 0, row: CGFloat = 0, maxX: CGFloat = 0
        for s in subviews {
            let size = s.sizeThatFits(.unspecified)
            if x > 0, x + size.width > width { x = 0; y += row + lineSpacing; row = 0 }
            pts.append(CGPoint(x: x, y: y))
            x += size.width + spacing
            row = max(row, size.height)
            maxX = max(maxX, x - spacing)
        }
        return (pts, CGSize(width: maxX, height: y + row))
    }
}

// MARK: - Puzzle drawings shared by the console and the manual

struct MorseGlyphs: View {
    let code: String
    var unit: CGFloat = 10
    var tint = Theme.amber
    var body: some View {
        HStack(spacing: unit * 0.5) {
            ForEach(Array(code.enumerated()), id: \.offset) { _, s in
                Capsule().fill(tint).overlay(Capsule().strokeBorder(Theme.ink, lineWidth: max(1.5, unit * 0.2)))
                    .frame(width: s == "." ? unit * 1.2 : unit * 3, height: unit * 1.2)
            }
        }
    }
}

/// Flat-top hexagon.
struct Hexagon: Shape {
    func path(in r: CGRect) -> Path {
        Path { p in
            p.addLines([CGPoint(x: r.minX, y: r.midY), CGPoint(x: r.minX + r.width / 4, y: r.minY),
                        CGPoint(x: r.maxX - r.width / 4, y: r.minY), CGPoint(x: r.maxX, y: r.midY),
                        CGPoint(x: r.maxX - r.width / 4, y: r.maxY), CGPoint(x: r.minX + r.width / 4, y: r.maxY)])
            p.closeSubpath()
        }
    }
}

/// Seven-cell shield array. Cell 7 is the centre; 1 is top, then clockwise.
struct HexFlower: View {
    var lit: Set<Int> = []
    var numbered = false          // manual diagram: printed on paper
    var onTap: ((Int) -> Void)?

    var body: some View {
        GeometryReader { g in
            let r = min(g.size.width / 5.3, g.size.height / 5.5)
            ZStack {
                ForEach(1...7, id: \.self) { n in
                    let c = Self.offset(n, r: r), on = lit.contains(n)
                    let fill: Color = numbered ? Theme.paper2 : on ? Theme.cyan : Theme.panelHi
                    Hexagon().fill(fill)
                        .overlay(alignment: .top) {
                            if on { Hexagon().fill(.white.opacity(0.3)).frame(height: 3.squareRoot() * r * 0.3).padding(.horizontal, r * 0.5).padding(.top, 5) }
                        }
                        .overlay(Hexagon().stroke(Theme.ink, style: StrokeStyle(lineWidth: 3, lineJoin: .round)))
                        .overlay { if numbered { Text("\(n)").font(Theme.font(20, .black)).foregroundStyle(Theme.ink) } }
                        .frame(width: 2 * r, height: 3.squareRoot() * r)
                        .contentShape(Hexagon())
                        .onTapGesture { onTap?(n) }
                        .position(x: g.size.width / 2 + c.x, y: g.size.height / 2 + c.y)
                }
            }
        }
    }

    static func offset(_ n: Int, r: CGFloat) -> CGPoint {
        guard n != 7 else { return .zero }
        let a = -CGFloat.pi / 2 + CGFloat(n - 1) * .pi / 3, d = r * 3.squareRoot() * 1.08
        return CGPoint(x: cos(a) * d, y: sin(a) * d)
    }
}

/// Constellation drawing; `turns` rotates by quarter turns clockwise.
struct StarPattern: View {
    let points: [CGPoint]
    var turns = 0
    var noise: [CGPoint] = []
    var star: CGFloat = 5
    var tint: Color = Theme.amber        // star fill
    var line: Color = Theme.snow.opacity(0.45)

    var body: some View {
        Canvas { ctx, size in
            let s = min(size.width, size.height), ox = (size.width - s) / 2, oy = (size.height - s) / 2
            func map(_ p: CGPoint) -> CGPoint {
                var q = p
                for _ in 0..<turns { q = CGPoint(x: 1 - q.y, y: q.x) }
                return CGPoint(x: ox + q.x * s, y: oy + q.y * s)
            }
            for n in noise {
                let p = map(n)
                ctx.fill(Path(ellipseIn: CGRect(x: p.x - 1.5, y: p.y - 1.5, width: 3, height: 3)), with: .color(line.opacity(0.8)))
            }
            var path = Path()
            path.addLines(points.map(map))
            ctx.stroke(path, with: .color(line), style: StrokeStyle(lineWidth: 2, lineCap: .round, dash: [5, 4]))
            for p in points.map(map) { Art.star(ctx, at: p, r: star, fill: tint) }
        }
    }
}

struct StrikeLights: View {
    let strikes: Int
    var size: CGFloat = 22
    var body: some View {
        HStack(spacing: 4) {
            ForEach(0..<Tuning.maxStrikes, id: \.self) { i in
                let hit = i < strikes
                Image(systemName: "xmark").font(.system(size: size * 0.5, weight: .black))
                    .foregroundStyle(hit ? Theme.snow : Theme.ink.opacity(0.5))
                    .frame(width: size, height: size)
                    .background(Circle().fill(hit ? Theme.red : Theme.panelHi))
                    .overlay(Circle().strokeBorder(Theme.ink, lineWidth: 2.5))
            }
        }
    }
}

struct LockLights: View {
    let solved: Set<Module>
    var size: CGFloat = 30, spacing: CGFloat = 6
    var body: some View {
        HStack(spacing: spacing) {
            ForEach(Module.allCases) { m in
                let ok = solved.contains(m)
                IconChip(symbol: ok ? "checkmark" : m.icon, fill: ok ? Theme.green : Theme.panelHi,
                         tint: ok ? Theme.ink : Theme.snow.opacity(0.7), size: size)
            }
        }
    }
}

// MARK: - Range panel

extension Tuning.Tier {
    /// Band colour, shared by the meter segments and the distance readout.
    var color: Color {
        switch self {
        case .veryClose: Theme.red        // clock races
        case .close: Theme.amber          // clock runs a little fast
        case .medium: Theme.green         // clock runs true
        case .far: Theme.violet           // clock slows, manual decays
        }
    }
}

/// Distance in metres over a segmented 0–8 m meter. UWB drives it on real phones; the slider is the debug stand-in.
struct RangePanel: View {
    @Environment(Mission.self) private var mission
    @State private var open = false

    var body: some View {
        let d = mission.distance, tint = Tuning.tier(d).color
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                IconChip(symbol: mission.sensorRanging ? "dot.radiowaves.left.and.right" : "slider.horizontal.3",
                         fill: tint, tint: Theme.ink, size: 28)
                Text(String(format: "%.1f m", d)).font(Theme.font(20, .black)).foregroundStyle(tint).inked(1.5, drop: 2)
                    .monospacedDigit().contentTransition(.numericText())
                Spacer(minLength: 4)
                Image(systemName: open ? "chevron.up" : "chevron.down").font(.system(size: 13, weight: .heavy))
                    .foregroundStyle(Theme.snow.opacity(0.6))
            }
            .frame(minHeight: 30)
            .contentShape(Rectangle())
            .onTapGesture { withAnimation(.snappy) { open.toggle() } }   // whole row toggles the settings
            Meter(distance: d)
            if open {
                VStack(alignment: .leading, spacing: 6) {
                    Text(mission.rangingNote).font(Theme.font(10, .bold)).foregroundStyle(Theme.snow.opacity(0.6))
                        .fixedSize(horizontal: false, vertical: true)
                    if !mission.sensorRanging {
                        Slider(value: Binding(get: { mission.distance }, set: { mission.setDistance($0) }), in: Tuning.rangeSpan)
                            .tint(tint)
                        Toggle(isOn: Binding(get: { mission.debugAligned }, set: { mission.setDebugAligned($0) })) {
                            Text("PHONES ALIGNED (DEBUG)").caption()
                        }
                        .tint(Theme.green)
                    }
                    if mission.bothHaveUWB {
                        Toggle(isOn: Binding(get: { mission.sensorRanging }, set: { mission.useSensor($0) })) {
                            Text("UWB SENSOR").caption()
                        }
                        .tint(Theme.green)
                    }
                }
                .transition(.opacity.combined(with: .move(edge: .top)))
            }
        }
        .chunk(padding: 12)
    }
}

/// Chunky 0–8 m meter: ink-outlined toy blocks in an ink tray. Each lit block takes its band colour,
/// and the block holding the current distance always matches the readout colour.
private struct Meter: View {
    let distance: Double
    private static let count = 16

    var body: some View {
        let span = Tuning.rangeSpan.upperBound - Tuning.rangeSpan.lowerBound
        let w = span / Double(Self.count)
        let head = min(Int((distance - Tuning.rangeSpan.lowerBound) / w), Self.count - 1)
        HStack(spacing: 3) {
            ForEach(0..<Self.count, id: \.self) { i in
                let lit = i <= head
                let c = i == head ? Tuning.tier(distance).color : Tuning.tier(Tuning.rangeSpan.lowerBound + (Double(i) + 0.5) * w).color
                RoundedRectangle(cornerRadius: 3, style: .continuous)
                    .fill(lit ? c : Theme.panelHi)
                    .overlay(alignment: .top) {
                        if lit { Capsule().fill(.white.opacity(0.45)).frame(height: 2).padding(.horizontal, 2).padding(.top, 2) }
                    }
                    .overlay(RoundedRectangle(cornerRadius: 3, style: .continuous).strokeBorder(Theme.ink, lineWidth: 2))
                    .frame(height: 14)
                    .offset(y: i == head ? -2 : 0)
            }
        }
        .padding(.horizontal, 5).padding(.vertical, 5)
        .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(Theme.ink.opacity(0.55))
            .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous).strokeBorder(Theme.ink, lineWidth: 2.5)))
        .animation(.snappy(duration: 0.2), value: head)
    }
}

// MARK: - End screen

struct EndScreen: View {
    @Environment(Mission.self) private var mission
    @Environment(\.verticalSizeClass) private var vertical
    let status: Status

    var body: some View {
        let won = status.phase == .won, tint = won ? Theme.green : Theme.red
        let layout = vertical == .compact ? AnyLayout(HStackLayout(spacing: 28)) : AnyLayout(VStackLayout(spacing: 18))
        ZStack {
            Theme.ink.opacity(0.7).ignoresSafeArea()
            layout {
                VStack(spacing: 12) {
                    Image(systemName: won ? "checkmark.seal.fill" : "burst.fill").font(.system(size: 54, weight: .black))
                        .foregroundStyle(tint).inked(2.5)
                    Text(won ? "CHARGE DEFUSED" : "SINGULARITY BREACH").font(Theme.display(26)).foregroundStyle(tint).inked()
                        .multilineTextAlignment(.center)
                    Text(status.phase == .timeout ? "The ship clock ran out." : status.phase == .overload ? "Too many wrong inputs."
                         : "All five locks sealed. CELESTIAL is safe.")
                        .font(Theme.font(15, .bold)).foregroundStyle(Theme.snow.opacity(0.85)).multilineTextAlignment(.center)
                }
                VStack(spacing: 12) {
                    VStack(alignment: .leading, spacing: 6) {
                        stat("SHIP TIME LEFT", clock(status.remaining))
                        stat("EARTH TIME USED", clock(status.earth))
                        stat("STRIKES", "\(status.strikes)/\(Tuning.maxStrikes)")
                        stat("LOCKS", "\(status.solved.count)/5")
                    }
                    .chunk(Theme.panelHi, radius: 14, padding: 12)
                    Button("NEW MISSION") { mission.newMission() }.buttonStyle(ChunkyButton(tint: tint))
                    Button("LEAVE ROOM") { mission.leave() }.buttonStyle(ChunkyButton(tint: Theme.metal, size: 13))
                }
                .frame(maxWidth: 300)
            }
            .chunk(padding: 24).padding(24)
        }
        .transition(.opacity)
    }

    private func stat(_ k: String, _ v: String) -> some View {
        HStack {
            Text(k).caption()
            Spacer()
            Text(v).font(Theme.font(15, .black)).foregroundStyle(Theme.snow).monospacedDigit()
        }
    }
}

/// Red thermal border/vignette that intensifies and pulses around screen edges as the ship clock runs down.
struct OverheatVignette: View {
    let remaining: Double
    let active: Bool

    /// Normalized heat 0...1: starts building gradually past ~75% clock, ramps up steeply in the final 2 minutes.
    private var heat: Double {
        guard active else { return 0 }
        let elapsed = min(max(1 - remaining / Tuning.shipTime, 0), 1)
        let base = max(0, (elapsed - 0.20) / 0.80)
        let critical = remaining < 90 ? (1 - max(remaining, 0) / 90) * 0.38 : 0
        return min(1, pow(base, 1.55) * 0.72 + critical)
    }

    var body: some View {
        let h = heat
        if h > 0.01 {
            TimelineView(.animation(minimumInterval: 1 / 20)) { tl in
                let t = tl.date.timeIntervalSinceReferenceDate
                let pulse = 0.82 + 0.18 * sin(t * (2.2 + 5.5 * h))
                let level = min(1, h * pulse)
                let spread = 34 + 90 * level
                ZStack {
                    // Edge-hugging thermal gradients on all four sides (keeps centre clear)
                    VStack(spacing: 0) {
                        LinearGradient(colors: [Theme.red.opacity(0.62 * level), Theme.orange.opacity(0.22 * level), .clear],
                                       startPoint: .top, endPoint: .bottom)
                            .frame(height: spread)
                        Spacer(minLength: 0)
                        LinearGradient(colors: [.clear, Theme.orange.opacity(0.22 * level), Theme.red.opacity(0.62 * level)],
                                       startPoint: .top, endPoint: .bottom)
                            .frame(height: spread)
                    }
                    HStack(spacing: 0) {
                        LinearGradient(colors: [Theme.red.opacity(0.58 * level), Theme.orange.opacity(0.18 * level), .clear],
                                       startPoint: .leading, endPoint: .trailing)
                            .frame(width: spread)
                        Spacer(minLength: 0)
                        LinearGradient(colors: [.clear, Theme.orange.opacity(0.18 * level), Theme.red.opacity(0.58 * level)],
                                       startPoint: .leading, endPoint: .trailing)
                            .frame(width: spread)
                    }
                    // Crisp inner heat rim around the display
                    Rectangle()
                        .strokeBorder(Theme.red.opacity(0.35 + 0.55 * level), lineWidth: 3 + 5 * level)
                }
            }
            .ignoresSafeArea()
            .allowsHitTesting(false)
        }
    }
}
