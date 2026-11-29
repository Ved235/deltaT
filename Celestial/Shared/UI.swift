import SwiftUI
#if canImport(UIKit)
import UIKit
#endif

/// CELESTIAL's art direction: realistic anime / manga sci-fi. Thin near-black linework, cel shading
/// (a soft gradient plus one hard-edged shadow band), rim highlights, dark low-key lighting.
/// Light comes from emissive things only: screens, warning lamps and clocks, which glow.
enum Theme {
    // Space, hull and surfaces
    static let bg = Color(hex: 0x05070D)          // deep space
    static let bg2 = Color(hex: 0x0E1526)         // blue haze
    static let ink = Color(hex: 0x06070C)         // every outline
    static let panel = Color(hex: 0x161C29)       // gunmetal panel
    static let panelHi = Color(hex: 0x252D3F)     // raised / secondary panel
    static let metal = Color(hex: 0x7E889C)       // brushed steel
    static let metalHi = Color(hex: 0xB4BDCD)
    static let screen = Color(hex: 0x040912)      // glass of every display
    static let paper = Color(hex: 0xECE4D1)       // Mission Control manual
    static let paper2 = Color(hex: 0xD9CEB6)
    static let snow = Color(hex: 0xE8EDF6)        // text on dark
    // Accents
    static let red = Color(hex: 0xF0434A)
    static let amber = Color(hex: 0xFFB13B)
    static let green = Color(hex: 0x3EE0A1)
    static let cyan = Color(hex: 0x56D2FF)
    static let violet = Color(hex: 0x9C86FF)
    static let orange = Color(hex: 0xFF7D3A)
    static let pink = Color(hex: 0xFF6DAD)

    /// Standard outline weight: thin manga linework.
    static let line: CGFloat = 1

    /// UI face: SF condensed, reads like printed cockpit placards.
    static func font(_ size: CGFloat, _ weight: Font.Weight = .bold) -> Font { .system(size: size, weight: weight).width(.condensed) }
    /// Wide display face for titles and keys.
    static func display(_ size: CGFloat) -> Font { .system(size: size, weight: .heavy).width(.expanded) }
    /// Digits on clocks and readouts.
    static func mono(_ size: CGFloat, _ weight: Font.Weight = .semibold) -> Font { .system(size: size, weight: weight, design: .monospaced) }
}

extension Color {
    init(hex: UInt32) {
        self.init(red: Double((hex >> 16) & 0xFF) / 255, green: Double((hex >> 8) & 0xFF) / 255, blue: Double(hex & 0xFF) / 255)
    }

    /// Linear blend toward `other` (0 = self, 1 = other).
    func mixed(_ other: Color, _ t: Double) -> Color {
        #if canImport(UIKit)
        var a = (r: CGFloat(0), g: CGFloat(0), b: CGFloat(0), al: CGFloat(0)), b = a
        UIColor(self).getRed(&a.r, green: &a.g, blue: &a.b, alpha: &a.al)
        UIColor(other).getRed(&b.r, green: &b.g, blue: &b.b, alpha: &b.al)
        let k = CGFloat(min(max(t, 0), 1))
        return Color(red: a.r + (b.r - a.r) * k, green: a.g + (b.g - a.g) * k, blue: a.b + (b.b - a.b) * k, opacity: a.al + (b.al - a.al) * k)
        #else
        return self
        #endif
    }
}

/// Planet art (Kenney Planets, CC0): fixed per destination name, so both phones show the same sprite.
enum Sprite {
    static func planet(_ name: String) -> Image {
        Image("planet-\((Rulebook.planets.firstIndex(of: name) ?? 0) % 8)")
    }
}

/// Planet sprite with a cel-shaded terminator and a rim light, so the flat sprite sits in the lit scene.
struct ShadedPlanet: View {
    let name: String
    var light = UnitPoint(x: 0.22, y: 0.18)
    var body: some View {
        let img = Sprite.planet(name).resizable().scaledToFit()
        img.overlay {
            GeometryReader { g in
                ZStack {
                    RadialGradient(stops: [.init(color: .clear, location: 0.5), .init(color: .black.opacity(0.5), location: 0.78),
                                           .init(color: .black.opacity(0.85), location: 1)],
                                   center: light, startRadius: 0, endRadius: g.size.width * 1.05)
                    LinearGradient(colors: [.white.opacity(0.2), .clear], startPoint: light, endPoint: .center)
                }
            }
            .mask(img)
        }
        .compositingGroup()
        .mangaTone(spacing: 3.5, strength: 1, lo: 0.04, hi: 0.5)
    }
}

// MARK: - Surfaces

/// Base of every panel: gunmetal gradient, one hard cel-shadow band, a rim highlight along the top,
/// a thin ink outline and a soft drop shadow.
struct Slab: View {
    var fill: Color = Theme.panel
    var radius: CGFloat = 14
    var drop: CGFloat = 5
    var body: some View {
        let shape = RoundedRectangle(cornerRadius: radius, style: .continuous)
        shape.fill(LinearGradient(colors: [fill.mixed(.white, 0.07), fill, fill.mixed(.black, 0.3)], startPoint: .top, endPoint: .bottom))
            .overlay {
                shape.fill(Color.black.opacity(0.2))
                    .mask(LinearGradient(stops: [.init(color: .clear, location: 0.6), .init(color: .black, location: 0.6)],
                                         startPoint: .top, endPoint: .bottom))
            }
            .compositingGroup()
            .mangaTone(spacing: 3.5, strength: 0.6, lo: 0.02, hi: 0.2)
            .overlay {
                shape.inset(by: 1.2).stroke(LinearGradient(colors: [.white.opacity(0.22), .white.opacity(0.03), .clear],
                                                           startPoint: .top, endPoint: .bottom), lineWidth: 0.75)
            }
            .overlay(shape.strokeBorder(Theme.ink, lineWidth: Theme.line))
            .shadow(color: .black.opacity(drop > 0 ? 0.6 : 0), radius: drop * 1.6, y: drop * 0.8)
    }
}

/// Recessed glass display: dark gradient, faint scanlines, inner shadow at the top edge.
struct ScreenGlass: View {
    var radius: CGFloat = 8
    var tint: Color = Theme.cyan
    var body: some View {
        let shape = RoundedRectangle(cornerRadius: radius, style: .continuous)
        shape.fill(LinearGradient(colors: [Theme.screen, tint.mixed(Theme.screen, 0.86)], startPoint: .top, endPoint: .bottom))
            .overlay {
                Canvas { ctx, size in
                    var lines = Path()
                    for y in stride(from: 0, through: size.height, by: 3) { lines.move(to: CGPoint(x: 0, y: y)); lines.addLine(to: CGPoint(x: size.width, y: y)) }
                    ctx.stroke(lines, with: .color(.white.opacity(0.025)), lineWidth: 1)
                }
                .clipShape(shape)
            }
            .overlay(shape.stroke(LinearGradient(colors: [.black.opacity(0.9), .clear], startPoint: .top, endPoint: .center), lineWidth: 3).clipShape(shape))
            .overlay(shape.strokeBorder(Theme.ink, lineWidth: Theme.line))
            .allowsHitTesting(false)
    }
}

extension View {
    func chunk(_ fill: Color = Theme.panel, radius: CGFloat = 14, padding: CGFloat = 14) -> some View {
        self.padding(padding).background(Slab(fill: fill, radius: radius))
    }

    /// Thin ink outline and a soft shadow, for type over busy art.
    func inked(_ w: CGFloat = 0.8, drop: CGFloat = 2) -> some View {
        let w = min(w, 1)
        return self.shadow(color: Theme.ink, radius: 0, x: w, y: 0).shadow(color: Theme.ink, radius: 0, x: -w, y: 0)
            .shadow(color: Theme.ink, radius: 0, x: 0, y: w).shadow(color: Theme.ink, radius: 0, x: 0, y: -w)
            .shadow(color: .black.opacity(0.7), radius: drop * 1.5, y: drop)
    }

    /// Emissive bloom: used only on clocks, lamps and screen content.
    func glow(_ c: Color, _ r: CGFloat = 8) -> some View {
        self.shadow(color: c.opacity(0.9), radius: r * 0.3).shadow(color: c.opacity(0.55), radius: r).shadow(color: c.opacity(0.3), radius: r * 2.2)
    }

    /// Manga print shading (screentone dots, hatching, cross-hatching) from `Manga.metal`.
    /// `lo`/`hi`: the luminance range of this surface, mapped from full shadow to fully lit.
    func mangaTone(spacing: CGFloat = 4.5, strength: Double = 1, lo: Double, hi: Double, ink: Color = Theme.ink) -> some View {
        colorEffect(ShaderLibrary.mangaTone(.float(spacing), .float(strength), .float(lo), .float(hi), .color(ink)))
    }

    func caption(_ tint: Color = Theme.snow.opacity(0.55)) -> some View { font(Theme.font(11, .heavy)).foregroundStyle(tint).kerning(1.4) }

    func codeField() -> some View {
        #if os(iOS)
        return textInputAutocapitalization(.characters).autocorrectionDisabled().keyboardType(.asciiCapable)
        #else
        return autocorrectionDisabled()
        #endif
    }
}

/// Glowing clock digits over faint "8" ghost segments, like a lit vacuum-fluorescent display.
struct GlowClock: View {
    let text: String
    var tint = Theme.amber
    var size: CGFloat = 30
    var body: some View {
        ZStack {
            Text(String(text.map { $0.isNumber ? "8" : $0 })).foregroundStyle(tint.opacity(0.07))
            Text(text)
                .foregroundStyle(LinearGradient(colors: [tint.mixed(.white, 0.6), tint], startPoint: .top, endPoint: .bottom))
                .glow(tint, size * 0.28)
        }
        .font(Theme.mono(size)).monospacedDigit().lineLimit(1)
    }
}

/// Hazard sign: red triangle with an exclamation mark. Blinks while `lit`.
struct WarningSign: View {
    var size: CGFloat = 22
    var lit = true
    var tint = Theme.red
    var body: some View {
        if lit {
            PhaseAnimator([false, true]) { on in face(on ? 1 : 0.35) } animation: { _ in .easeInOut(duration: 0.55) }
        } else {
            face(0)
        }
    }

    private func face(_ k: Double) -> some View {
        let fill = tint.mixed(.black, 0.75 - 0.75 * k)
        return ZStack {
            Triangle().fill(LinearGradient(colors: [fill.mixed(.white, 0.25 * k), fill, fill.mixed(.black, 0.35)], startPoint: .top, endPoint: .bottom))
            Triangle().stroke(Theme.ink, style: StrokeStyle(lineWidth: Theme.line, lineJoin: .round))
            Triangle(insetBy: size * 0.14).stroke(.white.opacity(0.25 + 0.35 * k), lineWidth: 0.6)
            Text("!").font(.system(size: size * 0.58, weight: .black)).foregroundStyle(Color.white.opacity(0.35 + 0.65 * k))
                .offset(y: size * 0.1)
        }
        .frame(width: size, height: size * 0.88)
        .shadow(color: tint.opacity(0.85 * k), radius: size * 0.25)
        .shadow(color: tint.opacity(0.45 * k), radius: size * 0.6)
    }
}

struct Triangle: Shape {
    var insetBy: CGFloat = 0
    func path(in r: CGRect) -> Path {
        let r = r.insetBy(dx: insetBy, dy: insetBy * 0.9)
        var p = Path()
        p.move(to: CGPoint(x: r.midX, y: r.minY))
        p.addLine(to: CGPoint(x: r.maxX, y: r.maxY))
        p.addLine(to: CGPoint(x: r.minX, y: r.maxY))
        p.closeSubpath()
        return p
    }
}

/// Small glowing indicator lamp.
struct Lamp: View {
    var on: Bool
    var tint = Theme.green
    var size: CGFloat = 10
    var body: some View {
        Circle()
            .fill(RadialGradient(colors: on ? [tint.mixed(.white, 0.7), tint, tint.mixed(.black, 0.4)] : [Theme.panelHi, Theme.ink],
                                 center: UnitPoint(x: 0.35, y: 0.3), startRadius: 0, endRadius: size * 0.7))
            .overlay(Circle().strokeBorder(Theme.ink, lineWidth: Theme.line))
            .frame(width: size, height: size)
            .shadow(color: on ? tint.opacity(0.9) : .clear, radius: size * 0.5)
    }
}

/// Physical cockpit key: brushed face, rim light, thin outline; sinks and darkens when pressed.
struct KeyButton: ButtonStyle {
    var tint: Color = Theme.amber
    var text: Color = Theme.ink
    var size: CGFloat = 13
    func makeBody(configuration: Configuration) -> some View { Face(configuration: configuration, tint: tint, text: text, size: size) }

    private struct Face: View {
        let configuration: Configuration, tint: Color, text: Color, size: CGFloat
        @Environment(\.isEnabled) private var enabled
        var body: some View {
            let down = configuration.isPressed && enabled
            let fill = enabled ? tint : Color(hex: 0x394256)
            let shape = RoundedRectangle(cornerRadius: 9, style: .continuous)
            configuration.label
                .font(Theme.display(size)).kerning(0.6)
                .foregroundStyle(enabled ? text : Theme.snow.opacity(0.35))
                .lineLimit(1).minimumScaleFactor(0.6)
                .frame(maxWidth: .infinity).padding(.vertical, 11).padding(.horizontal, 8)
                .background {
                    shape.fill(LinearGradient(colors: [fill.mixed(.white, down ? 0.05 : 0.28), fill, fill.mixed(.black, down ? 0.45 : 0.3)],
                                              startPoint: .top, endPoint: .bottom))
                        .overlay {
                            shape.fill(Color.black.opacity(0.16))
                                .mask(LinearGradient(stops: [.init(color: .clear, location: 0.58), .init(color: .black, location: 0.58)], startPoint: .top, endPoint: .bottom))
                        }
                        .compositingGroup()
                        .mangaTone(spacing: 3, strength: 0.9, lo: 0.25, hi: 0.7)
                        .overlay(shape.inset(by: 1.3).stroke(.white.opacity(down ? 0.08 : 0.35), lineWidth: 0.7))
                        .overlay(shape.strokeBorder(Theme.ink, lineWidth: Theme.line))
                }
                .shadow(color: enabled && tint != Theme.metal ? fill.opacity(down ? 0.6 : 0.25) : .clear, radius: down ? 10 : 6)
                .shadow(color: .black.opacity(0.6), radius: down ? 1 : 3, y: down ? 0.5 : 2.5)
                .offset(y: down ? 1.5 : 0)
                .animation(.snappy(duration: 0.08), value: down)
                .onChange(of: down) { _, d in if d { Sound.play(.key) } }
        }
    }
}

/// Round chip holding an SF Symbol.
struct IconChip: View {
    let symbol: String
    var fill: Color = Theme.panelHi
    var tint: Color = Theme.snow
    var size: CGFloat = 30
    var body: some View {
        Image(systemName: symbol).font(.system(size: size * 0.44, weight: .bold))
            .foregroundStyle(tint)
            .frame(width: size, height: size)
            .background(Circle().fill(LinearGradient(colors: [fill.mixed(.white, 0.2), fill, fill.mixed(.black, 0.35)], startPoint: .top, endPoint: .bottom)))
            .overlay(Circle().inset(by: 1.2).stroke(.white.opacity(0.2), lineWidth: 0.6))
            .overlay(Circle().strokeBorder(Theme.ink, lineWidth: Theme.line))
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
    var glowing = false
    var body: some View {
        HStack(spacing: unit * 0.5) {
            ForEach(Array(code.enumerated()), id: \.offset) { _, s in
                Capsule().fill(tint).overlay(Capsule().strokeBorder(Theme.ink, lineWidth: Theme.line * 0.8))
                    .frame(width: s == "." ? unit * 1.2 : unit * 3, height: unit * 1.2)
            }
        }
        .shadow(color: glowing ? tint.opacity(0.7) : .clear, radius: unit * 0.6)
    }
}

/// Flat-top hexagon.
struct Hexagon: InsettableShape {
    var inset: CGFloat = 0
    func path(in r: CGRect) -> Path {
        let r = r.insetBy(dx: inset, dy: inset)
        return Path { p in
            p.addLines([CGPoint(x: r.minX, y: r.midY), CGPoint(x: r.minX + r.width / 4, y: r.minY),
                        CGPoint(x: r.maxX - r.width / 4, y: r.minY), CGPoint(x: r.maxX, y: r.midY),
                        CGPoint(x: r.maxX - r.width / 4, y: r.maxY), CGPoint(x: r.minX + r.width / 4, y: r.maxY)])
            p.closeSubpath()
        }
    }
    func inset(by amount: CGFloat) -> Hexagon { Hexagon(inset: inset + amount) }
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
                    cell(n, on: on)
                        .frame(width: 2 * r, height: 3.squareRoot() * r)
                        .contentShape(Hexagon())
                        .onTapGesture { onTap?(n) }
                        .position(x: g.size.width / 2 + c.x, y: g.size.height / 2 + c.y)
                }
            }
        }
    }

    @ViewBuilder private func cell(_ n: Int, on: Bool) -> some View {
        if numbered {
            Hexagon().fill(Theme.paper2.opacity(0.6))
                .overlay(Hexagon().stroke(Theme.ink.opacity(0.85), style: StrokeStyle(lineWidth: Theme.line * 1.2, lineJoin: .round)))
                .overlay { Text("\(n)").font(Theme.font(20, .heavy)).foregroundStyle(Theme.ink) }
        } else {
            let fill = on ? Theme.cyan : Theme.panelHi
            Hexagon().fill(LinearGradient(colors: [fill.mixed(.white, on ? 0.45 : 0.1), fill, fill.mixed(.black, 0.45)], startPoint: .top, endPoint: .bottom))
                .overlay(Hexagon().inset(by: 4).stroke(.white.opacity(on ? 0.5 : 0.12), lineWidth: 0.7))
                .overlay(Hexagon().stroke(Theme.ink, style: StrokeStyle(lineWidth: Theme.line, lineJoin: .round)))
                .shadow(color: on ? Theme.cyan.opacity(0.75) : .clear, radius: 10)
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
    var line: Color = Theme.snow.opacity(0.4)
    var glowing = false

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
                ctx.fill(Path(ellipseIn: CGRect(x: p.x - 1.2, y: p.y - 1.2, width: 2.4, height: 2.4)), with: .color(line.opacity(0.9)))
            }
            var path = Path()
            path.addLines(points.map(map))
            ctx.stroke(path, with: .color(line), style: StrokeStyle(lineWidth: 1, lineCap: .round, dash: [4, 3]))
            var c = ctx
            if glowing { c.addFilter(.shadow(color: tint.opacity(0.8), radius: star * 0.9)) }
            for p in points.map(map) { Art.star(c, at: p, r: star, fill: tint) }
        }
    }
}

struct StrikeLights: View {
    let strikes: Int
    var size: CGFloat = 20
    var body: some View {
        HStack(spacing: 4) {
            ForEach(0..<Tuning.maxStrikes, id: \.self) { i in
                let hit = i < strikes
                let fill = hit ? Theme.red : Theme.panelHi
                Image(systemName: "xmark").font(.system(size: size * 0.48, weight: .black))
                    .foregroundStyle(hit ? Color.white : Theme.snow.opacity(0.18))
                    .frame(width: size, height: size)
                    .background(Circle().fill(LinearGradient(colors: [fill.mixed(.white, 0.25), fill, fill.mixed(.black, 0.4)], startPoint: .top, endPoint: .bottom)))
                    .overlay(Circle().strokeBorder(Theme.ink, lineWidth: Theme.line))
                    .shadow(color: hit ? Theme.red.opacity(0.8) : .clear, radius: 6)
            }
        }
    }
}

struct LockLights: View {
    let solved: Set<Module>
    var size: CGFloat = 26, spacing: CGFloat = 5
    var body: some View {
        HStack(spacing: spacing) {
            ForEach(Module.allCases) { m in
                let ok = solved.contains(m)
                IconChip(symbol: ok ? "checkmark" : m.icon, fill: ok ? Theme.green : Theme.panelHi,
                         tint: ok ? Theme.ink : Theme.snow.opacity(0.6), size: size)
                    .shadow(color: ok ? Theme.green.opacity(0.7) : .clear, radius: 6)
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
        VStack(alignment: .leading, spacing: 7) {
            HStack(spacing: 8) {
                Image(systemName: mission.sensorRanging ? "dot.radiowaves.left.and.right" : "slider.horizontal.3")
                    .font(.system(size: 13, weight: .bold)).foregroundStyle(tint).glow(tint, 4)
                Text(String(format: "%.1f m", d)).font(Theme.mono(16)).foregroundStyle(tint.mixed(.white, 0.5)).glow(tint, 5)
                    .monospacedDigit().contentTransition(.numericText())
                Text(tier.rawValue).font(Theme.font(10, .heavy)).foregroundStyle(tint).kerning(1)
                    .padding(.horizontal, 6).padding(.vertical, 2)
                    .overlay(Capsule().strokeBorder(tint.opacity(0.7), lineWidth: Theme.line))
                Spacer(minLength: 4)
                if !compact { readout(d, tint) }
                Image(systemName: open ? "chevron.up" : "chevron.down").font(.system(size: 12, weight: .bold))
                    .foregroundStyle(Theme.snow.opacity(0.5))
            }
            .frame(minHeight: 24)
            .contentShape(Rectangle())
            .onTapGesture { withAnimation(.snappy) { open.toggle() } }   // whole row toggles the settings
            if compact { readout(d, tint) }
            Meter(level: lvl)
            if open {
                VStack(alignment: .leading, spacing: 6) {
                    Text(mission.rangingNote).font(Theme.font(11, .semibold)).foregroundStyle(Theme.snow.opacity(0.6))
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
        .chunk(Theme.panel.opacity(0.92), radius: 12, padding: 10)
    }

    private func readout(_ d: Double, _ tint: Color) -> some View {
        Text(role == .astronaut
             ? String(format: "γ %.2f · CLOCK ×%.2f", mission.gamma, 1 / mission.gamma)
             : "LEGIBILITY \(Int(((1 - Tuning.glitch(d)) * 100).rounded()))%")
            .font(Theme.mono(10, .medium)).foregroundStyle(tint.opacity(0.9)).monospacedDigit()
    }
}

/// Segmented close→far meter of glowing cells.
private struct Meter: View {
    let level: Double
    var body: some View {
        HStack(spacing: 2.5) {
            ForEach(0..<14, id: \.self) { i in
                let f = Double(i) / 13, on = f <= level + 0.001 && (level > 0 || i == 0)
                let c = f < 0.34 ? Theme.green : f < 0.67 ? Theme.amber : Theme.red
                RoundedRectangle(cornerRadius: 1).fill(on ? c : c.opacity(0.1)).frame(height: 6)
                    .shadow(color: on ? c.opacity(0.8) : .clear, radius: 3)
            }
        }
        .padding(3)
        .background(RoundedRectangle(cornerRadius: 4).fill(Theme.screen).overlay(RoundedRectangle(cornerRadius: 4).strokeBorder(Theme.ink, lineWidth: Theme.line)))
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
            Color.black.opacity(0.72).ignoresSafeArea()
            layout {
                VStack(spacing: 12) {
                    if won {
                        Image(systemName: "checkmark.seal.fill").font(.system(size: 52, weight: .bold)).foregroundStyle(tint).glow(tint, 10)
                    } else {
                        WarningSign(size: 60)
                    }
                    Text(won ? "CHARGE DEFUSED" : "SINGULARITY BREACH").font(Theme.display(22)).foregroundStyle(tint.mixed(.white, 0.35))
                        .glow(tint, 6).multilineTextAlignment(.center)
                    Text(status.phase == .timeout ? "The ship clock ran out." : status.phase == .overload ? "Too many wrong inputs."
                         : "All five locks sealed. CELESTIAL is safe.")
                        .font(Theme.font(15, .semibold)).foregroundStyle(Theme.snow.opacity(0.8)).multilineTextAlignment(.center)
                }
                VStack(spacing: 12) {
                    VStack(alignment: .leading, spacing: 6) {
                        stat("SHIP TIME LEFT", clock(status.remaining), Theme.amber)
                        stat("EARTH TIME USED", clock(status.earth), Theme.cyan)
                        stat("STRIKES", "\(status.strikes)/\(Tuning.maxStrikes)", Theme.red)
                        stat("LOCKS", "\(status.solved.count)/5", Theme.green)
                    }
                    .padding(12)
                    .background(ScreenGlass(radius: 10))
                    Button("NEW MISSION") { mission.newMission() }.buttonStyle(KeyButton(tint: tint))
                    Button("LEAVE ROOM") { mission.leave() }.buttonStyle(KeyButton(tint: Theme.metal, size: 12))
                }
                .frame(maxWidth: 300)
            }
            .chunk(padding: 24).padding(24)
        }
        .transition(.opacity)
    }

    private func stat(_ k: String, _ v: String, _ tint: Color) -> some View {
        HStack {
            Text(k).caption()
            Spacer()
            GlowClock(text: v, tint: tint, size: 15)
        }
    }
}

/// Perforated speaker grille (intercoms).
struct SpeakerGrille: View {
    var body: some View {
        Canvas { ctx, size in
            let r = CGRect(origin: .zero, size: size)
            ctx.fill(Path(roundedRect: r, cornerRadius: 6),
                     with: .linearGradient(Gradient(colors: [Color(hex: 0x1B2130), Color(hex: 0x0A0D14)]), startPoint: .zero, endPoint: CGPoint(x: 0, y: size.height)))
            for row in 0..<Int((size.height - 4) / 7) {
                for col in 0..<Int((size.width - 4) / 7) {
                    let c = CGPoint(x: 5.5 + CGFloat(col) * 7, y: 5.5 + CGFloat(row) * 7)
                    ctx.fill(Art.circle(c, 1.6), with: .color(.black))
                    ctx.fill(Art.circle(CGPoint(x: c.x, y: c.y + 0.9), 0.8), with: .color(.white.opacity(0.08)))
                }
            }
            ctx.stroke(Path(roundedRect: r.insetBy(dx: 0.5, dy: 0.5), cornerRadius: 6), with: .color(Theme.ink), lineWidth: Theme.line)
        }
    }
}
