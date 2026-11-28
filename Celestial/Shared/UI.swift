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

    /// Cartoon outlined text: ink stroke on all sides plus a hard drop.
    func inked(_ w: CGFloat = 2, drop: CGFloat = 3) -> some View {
        self.shadow(color: Theme.ink, radius: 0, x: w, y: 0).shadow(color: Theme.ink, radius: 0, x: -w, y: 0)
            .shadow(color: Theme.ink, radius: 0, x: 0, y: w).shadow(color: Theme.ink, radius: 0, x: 0, y: -w)
            .shadow(color: Theme.ink, radius: 0, x: 0, y: drop)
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

/// Distance readout + gameplay consequence. UWB drives it on real phones; the slider is the debug stand-in.
struct RangePanel: View {
    @Environment(Mission.self) private var mission
    let role: Role
    var compact = false            // narrow side rail: readout drops to its own line
    @State private var open = false

    var body: some View {
        let d = mission.distance, tier = Tuning.tier(d), lvl = Tuning.level(d)
        let tint = tier == .close ? Theme.green : tier == .medium ? Theme.amber : Theme.red
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                IconChip(symbol: mission.sensorRanging ? "dot.radiowaves.left.and.right" : "slider.horizontal.3",
                         fill: tint, tint: Theme.ink, size: 28)
                Text(String(format: "%.1f m", d)).font(Theme.font(18, .black)).foregroundStyle(Theme.snow)
                    .monospacedDigit().contentTransition(.numericText())
                Text(tier.rawValue).font(Theme.font(10, .black)).foregroundStyle(Theme.ink)
                    .padding(.horizontal, 7).padding(.vertical, 3)
                    .background(Capsule().fill(tint)).overlay(Capsule().strokeBorder(Theme.ink, lineWidth: 2))
                Spacer(minLength: 4)
                if !compact { readout(d, tint) }
                Image(systemName: open ? "chevron.up" : "chevron.down").font(.system(size: 13, weight: .heavy))
                    .foregroundStyle(Theme.snow.opacity(0.6))
            }
            .frame(minHeight: 30)
            .contentShape(Rectangle())
            .onTapGesture { withAnimation(.snappy) { open.toggle() } }   // whole row toggles the settings
            if compact { readout(d, tint) }
            Meter(level: lvl)
            if open {
                VStack(alignment: .leading, spacing: 6) {
                    Text(mission.rangingNote).font(Theme.font(10, .bold)).foregroundStyle(Theme.snow.opacity(0.6))
                        .fixedSize(horizontal: false, vertical: true)
                    if !mission.sensorRanging {
                        Slider(value: Binding(get: { mission.distance }, set: { mission.setDistance($0) }), in: Tuning.rangeSpan)
                            .tint(tint)
                    }
                    if mission.uwbAvailable {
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

    private func readout(_ d: Double, _ tint: Color) -> some View {
        Text(role == .astronaut
             ? String(format: "γ %.2f · CLOCK ×%.2f", mission.gamma, 1 / mission.gamma)
             : "LEGIBILITY \(Int(((1 - Tuning.glitch(d)) * 100).rounded()))%")
            .font(Theme.font(11, .heavy)).foregroundStyle(tint).monospacedDigit()
    }
}

/// Segmented close→far meter.
private struct Meter: View {
    let level: Double
    var body: some View {
        HStack(spacing: 3) {
            ForEach(0..<12, id: \.self) { i in
                let f = Double(i) / 11, on = f <= level + 0.001 && (level > 0 || i == 0)
                let c = f < 0.34 ? Theme.green : f < 0.67 ? Theme.amber : Theme.red
                RoundedRectangle(cornerRadius: 2).fill(on ? c : Theme.ink.opacity(0.45)).frame(height: 8)
            }
        }
        .padding(3)
        .background(RoundedRectangle(cornerRadius: 5).fill(Theme.ink.opacity(0.6)))
        .animation(.easeOut, value: level)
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
