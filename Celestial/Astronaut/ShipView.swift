import SwiftUI

/// Astronaut screen, landscape: deck fills the screen, controls sit on side rails to keep the map tall.
struct ShipView: View {
    @Environment(Mission.self) private var mission
    let ship: Ship
    #if targetEnvironment(simulator) || !os(iOS)
    @FocusState private var focused: Bool
    #endif
    @State private var flash = false
    private static let rail: CGFloat = 206

    var body: some View {
        ZStack {
            DeckCanvas(ship: ship, beta: Tuning.beta(mission.distance)).ignoresSafeArea()
            Theme.red.opacity(flash ? 0.35 : 0).ignoresSafeArea().allowsHitTesting(false)
            HStack(spacing: 0) {
                VStack(alignment: .leading, spacing: 10) {
                    HUD(ship: ship)
                    Spacer(minLength: 0)
                    Joystick(ship: ship)
                }
                .frame(width: Self.rail, alignment: .leading)
                Spacer(minLength: 0)
                VStack(alignment: .trailing, spacing: 10) {
                    RangePanel()
                    Spacer(minLength: 0)
                    UseButton(ship: ship)
                }
                .frame(width: Self.rail, alignment: .trailing)
            }
            .padding(.vertical, 10)
            if let s = ship.open {
                ConsoleOverlay(station: s, ship: ship).transition(.scale(scale: 0.92).combined(with: .opacity))
            }
            OverheatVignette(remaining: ship.remaining, active: ship.phase == .playing)
            if ship.phase != .playing { EndScreen(status: ship.status(rate: mission.rate)) }
        }
        .ignoresSafeArea(.keyboard)
        .animation(.snappy(duration: 0.25), value: ship.open)
        .animation(.easeInOut, value: ship.phase)
        #if targetEnvironment(simulator) || !os(iOS)
        .focusable()
        .focused($focused)
        .focusEffectDisabled()
        .onKeyPress(phases: [.down, .up]) { press in     // hardware keyboard for simulator / Mac
            if ship.open != nil {
                if press.phase == .down, press.key == .escape { ship.open = nil; return .handled }
                return .ignored
            }
            if let dir = Self.dir(for: press) {
                if press.phase == .down { ship.keys.insert(dir) } else { ship.keys.remove(dir) }
                return .handled
            }
            if press.phase == .down, press.characters.lowercased() == "e" || press.key == .space { ship.use(); return .handled }
            return .ignored
        }
        .onAppear { focused = true }
        #endif
        .onChange(of: ship.open) { _, open in
            #if targetEnvironment(simulator) || !os(iOS)
            if open == nil { focused = true }
            #endif
            if ship.phase == .playing { Sound.play(open == nil ? .close : .open) }
        }
        .onChange(of: ship.solved.count) { old, new in if new > old { Sound.play(.seal) } }
        .onChange(of: ship.phase) { _, p in if p != .playing { Sound.play(p == .won ? .win : .lose) } }
        .onChange(of: ship.nearby) { _, n in if n != nil { Sound.play(.tap) } }
        .onChange(of: ship.strikes) { old, new in
            guard new > old else { return }
            Sound.play(.strike)
            flash = true
            withAnimation(.easeOut(duration: 0.6)) { flash = false }
        }
        .sensoryFeedback(.error, trigger: ship.strikes) { old, new in new > old }
        .sensoryFeedback(.success, trigger: ship.solved.count) { old, new in new > old }
        .sensoryFeedback(.selection, trigger: ship.nearby)
        .persistentSystemOverlays(.hidden)
    }

    private static func dir(for press: KeyPress) -> Dir? {
        switch (press.characters.lowercased(), press.key) {
        case ("w", _), (_, .upArrow): .w
        case ("a", _), (_, .leftArrow): .a
        case ("s", _), (_, .downArrow): .s
        case ("d", _), (_, .rightArrow): .d
        default: nil
        }
    }
}

// MARK: - HUD

private struct HUD: View {
    let ship: Ship

    var body: some View {
        let low = ship.remaining < 60
        VStack(alignment: .leading, spacing: 6) {
            Text("CHARGE CLOCK").caption()
            Text(clock(ship.remaining)).font(Theme.font(32, .black)).monospacedDigit()
                .foregroundStyle(low ? Theme.red : Theme.amber).inked(1.5, drop: 2.5)
            HStack(spacing: 6) {
                StrikeLights(strikes: ship.strikes, size: 22)
                Spacer(minLength: 2)
                VStack(alignment: .trailing, spacing: 0) {
                    Text("EARTH").font(Theme.font(9, .heavy)).foregroundStyle(Theme.snow.opacity(0.5))
                    Text("+" + clock(ship.earth)).font(Theme.font(11, .heavy)).foregroundStyle(Theme.snow.opacity(0.8)).monospacedDigit()
                }
            }
            LockLights(solved: ship.solved, size: 30, spacing: 4)
        }
        .chunk(padding: 12)
    }
}

// MARK: - Controls

/// Analog thumbstick: knob offset / travel → ship.stick (0...1), with a small dead zone.
private struct Joystick: View {
    let ship: Ship
    @State private var knob = CGSize.zero
    @State private var active = false
    private let size: CGFloat = 136, travel: CGFloat = 44, dead: CGFloat = 6

    var body: some View {
        ZStack {
            Circle().fill(Theme.ink).offset(y: 5)
            Circle().fill(Theme.panel).overlay(Circle().strokeBorder(Theme.ink, lineWidth: 3))
            Circle().inset(by: 18).fill(Theme.ink.opacity(0.35))
            ForEach(0..<4, id: \.self) { i in
                Image(systemName: "arrowtriangle.up.fill").font(.system(size: 12, weight: .black))
                    .foregroundStyle(Theme.snow.opacity(active ? 0.75 : 0.4))
                    .offset(y: -size / 2 + 13)
                    .rotationEffect(.degrees(Double(i) * 90))
            }
            ZStack {
                Circle().fill(Theme.ink).offset(y: active ? 2 : 5)
                Circle().fill(Theme.amber)
                    .overlay(alignment: .topLeading) {
                        Ellipse().fill(.white.opacity(0.5)).frame(width: 18, height: 11).rotationEffect(.degrees(-30)).offset(x: 12, y: 11)
                    }
                    .overlay(Circle().strokeBorder(Theme.ink, lineWidth: 3))
                    .overlay(Circle().inset(by: 14).strokeBorder(Theme.ink.opacity(0.25), lineWidth: 2))
            }
            .frame(width: 60, height: 60)
            .offset(knob)
        }
        .frame(width: size, height: size)
        .contentShape(Circle().inset(by: -24))
        .gesture(
            DragGesture(minimumDistance: 0)
                .onChanged { v in
                    let dx = v.location.x - size / 2, dy = v.location.y - size / 2
                    let len = hypot(dx, dy), k = len > travel ? travel / len : 1
                    active = true
                    knob = CGSize(width: dx * k, height: dy * k)
                    ship.stick = len < dead ? .zero : CGVector(dx: knob.width / travel, dy: knob.height / travel)
                }
                .onEnded { _ in
                    ship.stick = .zero
                    active = false
                    withAnimation(.spring(duration: 0.25, bounce: 0.4)) { knob = .zero }
                }
        )
        .onChange(of: ship.open) { _, open in
            if open != nil {
                active = false
                knob = .zero
            }
        }
    }
}

private struct UseButton: View {
    let ship: Ship
    var body: some View {
        let station = ship.nearby
        let icon: String = switch station {
        case .module(let m)?: m.icon
        case .core?: "circle.hexagongrid.fill"
        case nil: "hand.point.up.left.fill"
        }
        Button { ship.use() } label: {
            VStack(spacing: 2) {
                Image(systemName: icon).font(.system(size: 30, weight: .black))
                Text("USE").font(Theme.display(16))
            }
        }
        .buttonStyle(RoundKey(on: station != nil))
        .disabled(station == nil)
        .animation(.snappy, value: station)
    }
}

/// Big round arcade key with a lip.
private struct RoundKey: ButtonStyle {
    let on: Bool
    func makeBody(configuration: Configuration) -> some View {
        let down = configuration.isPressed && on, lip: CGFloat = 6
        let fill = on ? Theme.amber : Theme.panelHi
        configuration.label
            .foregroundStyle(on ? Theme.ink : Theme.snow.opacity(0.35))
            .frame(width: 108, height: 108)
            .background {
                Circle().fill(fill)
                    .overlay(alignment: .top) { Capsule().fill(.white.opacity(0.4)).frame(width: 44, height: 5).padding(.top, 10) }
                    .overlay(Circle().strokeBorder(Theme.ink, lineWidth: 3.5))
            }
            .offset(y: down ? lip : 0)
            .background { Circle().fill(fill).overlay(Circle().fill(Theme.ink.opacity(0.4))).overlay(Circle().strokeBorder(Theme.ink, lineWidth: 3.5)).offset(y: lip) }
            .padding(.bottom, lip)
            .animation(.snappy(duration: 0.08), value: down)
    }
}

// MARK: - Deck

private struct DeckCanvas: View {
    let ship: Ship
    let beta: Double
    private static let stars: [(x: CGFloat, y: CGFloat, z: CGFloat)] = {
        var rng = SeededRNG(state: 42)
        return (0..<140).map { _ in (.random(in: 0...1, using: &rng), .random(in: 0...1, using: &rng), .random(in: 0.25...1, using: &rng)) }
    }()

    var body: some View {
        // Read observed state here so SwiftUI re-renders the canvas every tick.
        let pos = ship.pos, t = ship.time, right = ship.faceRight, moving = ship.moving, facing = ship.facing
        let solved = ship.solved, near = ship.nearby, urgency = 1 - ship.remaining / Tuning.shipTime
        let zoom: CGFloat = 0.74

        Canvas { ctx, size in
            ctx.fill(Path(CGRect(origin: .zero, size: size)),
                     with: .linearGradient(Gradient(colors: [Theme.bg2, Theme.bg]), startPoint: .zero, endPoint: CGPoint(x: size.width * 0.4, y: size.height)))
            // Stars stretch into streaks as β → 1: the ship is visibly relativistic.
            var dim = Path(), mid = Path(), bright = Path()
            let streakBase = CGFloat(0.5 + beta * 60)
            for (i, s) in Self.stars.enumerated() {
                let x = wrap(s.x * size.width - pos.x * 0.12 * s.z, size.width)
                let y = wrap(s.y * size.height + CGFloat(t * (20 + 600 * beta)) * s.z - pos.y * 0.12 * s.z, size.height)
                if beta < 0.15, i % 11 == 0 {
                    Art.sparkle(ctx, at: CGPoint(x: x, y: y), r: 4 * s.z * CGFloat(0.6 + 0.4 * abs(sin(t * 1.5 + Double(i)))), color: Theme.snow.opacity(0.85))
                    continue
                }
                let p1 = CGPoint(x: x, y: y), p2 = CGPoint(x: x, y: y - streakBase * s.z)
                if s.z < 0.50 { dim.move(to: p1); dim.addLine(to: p2) }
                else if s.z < 0.78 { mid.move(to: p1); mid.addLine(to: p2) }
                else { bright.move(to: p1); bright.addLine(to: p2) }
            }
            ctx.stroke(dim, with: .color(Theme.snow.opacity(0.50)), style: StrokeStyle(lineWidth: 0.9, lineCap: .round))
            ctx.stroke(mid, with: .color(Theme.snow.opacity(0.68)), style: StrokeStyle(lineWidth: 1.4, lineCap: .round))
            ctx.stroke(bright, with: .color(Theme.snow.opacity(0.84)), style: StrokeStyle(lineWidth: 2.0, lineCap: .round))

            ctx.translateBy(x: size.width / 2, y: size.height / 2)
            ctx.scaleBy(x: zoom, y: zoom)
            ctx.translateBy(x: -pos.x, y: -pos.y)

            DeckArt.exterior(ctx, t: t, beta: beta)
            DeckArt.interior(ctx, t: t)

            // Depth-sorted props + consoles + charge + astronaut (3/4 view: lower on screen = in front).
            let feet = CGPoint(x: pos.x, y: pos.y + 14)
            var sprites: [(y: CGFloat, draw: (GraphicsContext) -> Void)] = DeckArt.props(t: t)
            for room in Deck.rooms {
                guard let st = room.station else { continue }
                if st == .core {
                    sprites.append((room.console.y + 40, { DeckArt.charge($0, at: room.console, t: t, urgency: urgency, solved: solved, near: near == .core) }))
                } else if case .module(let m) = st {
                    let ok = solved.contains(m), hi = near == st
                    if room.console.y - room.rect.minY < 60 {
                        sprites.append((room.rect.minY + 10, { DeckArt.wallConsole($0, room: room, module: m, ok: ok, near: hi, t: t) }))
                    } else {
                        sprites.append((room.console.y + 16, { DeckArt.standConsole($0, at: room.console, tint: room.tint, module: m, ok: ok, near: hi, t: t) }))
                    }
                }
            }
            sprites.append((feet.y, { Art.astronaut($0, at: feet, right: right, walk: t * 14, moving: moving, facing: facing, scale: 0.88) }))
            for s in sprites.sorted(by: { $0.y < $1.y }) { s.draw(ctx) }
        }
    }

    private func wrap(_ v: CGFloat, _ m: CGFloat) -> CGFloat {
        let r = v.truncatingRemainder(dividingBy: m)
        return r < 0 ? r + m : r
    }
}

/// The ship, drawn in world points: hull silhouette, rooms with their own floors and back walls, and props.
private enum DeckArt {
    struct Look { let floor: Color; let seam: Color; let wall: Color; let pattern: Pattern }
    enum Pattern { case checker, plates, tiles, grate }

    static let wallH: CGFloat = 30
    static let corridorLook = Look(floor: Color(hex: 0xA9B5CB), seam: Color(hex: 0x8E9BB4), wall: Color(hex: 0x66739A), pattern: .tiles)
    static let looks: [String: Look] = [
        "NAVIGATION": Look(floor: Color(hex: 0x3A4A75), seam: Color(hex: 0x2D3A60), wall: Color(hex: 0x5B4E91), pattern: .plates),
        "COMMS": Look(floor: Color(hex: 0xD4BC92), seam: Color(hex: 0xC0A67A), wall: Color(hex: 0xA8683F), pattern: .checker),
        "SHIELDS": Look(floor: Color(hex: 0x5F86C4), seam: Color(hex: 0x5075B0), wall: Color(hex: 0x36589A), pattern: .tiles),
        "CORE": Look(floor: Color(hex: 0x4D4569), seam: Color(hex: 0x3F3859), wall: Color(hex: 0x8A3B4F), pattern: .plates),
        "ELECTRICAL": Look(floor: Color(hex: 0x6E6A49), seam: Color(hex: 0x58553A), wall: Color(hex: 0x8A7434), pattern: .grate),
        "CARGO": Look(floor: Color(hex: 0x868B9B), seam: Color(hex: 0x737889), wall: Color(hex: 0x5E6478), pattern: .tiles),
        "REACTOR": Look(floor: Color(hex: 0x3F8279), seam: Color(hex: 0x346E67), wall: Color(hex: 0x2B6066), pattern: .checker),
    ]

    // MARK: Static geometry

    static let hull: Path = {
        var p = Path()
        p.move(to: CGPoint(x: 450, y: -50))
        p.addCurve(to: CGPoint(x: 625, y: 60), control1: CGPoint(x: 545, y: -50), control2: CGPoint(x: 610, y: -5))
        p.addLine(to: CGPoint(x: 640, y: 250))
        p.addQuadCurve(to: CGPoint(x: 880, y: 272), control: CGPoint(x: 650, y: 272))
        p.addQuadCurve(to: CGPoint(x: 910, y: 320), control: CGPoint(x: 910, y: 272))
        p.addLine(to: CGPoint(x: 910, y: 1060))
        p.addQuadCurve(to: CGPoint(x: 880, y: 1110), control: CGPoint(x: 910, y: 1095))
        p.addLine(to: CGPoint(x: 650, y: 1340))
        p.addLine(to: CGPoint(x: 250, y: 1340))
        p.addLine(to: CGPoint(x: 20, y: 1110))
        p.addQuadCurve(to: CGPoint(x: -10, y: 1060), control: CGPoint(x: -10, y: 1095))
        p.addLine(to: CGPoint(x: -10, y: 320))
        p.addQuadCurve(to: CGPoint(x: 20, y: 272), control: CGPoint(x: -10, y: 272))
        p.addQuadCurve(to: CGPoint(x: 260, y: 250), control: CGPoint(x: 250, y: 272))
        p.addLine(to: CGPoint(x: 275, y: 60))
        p.addCurve(to: CGPoint(x: 450, y: -50), control1: CGPoint(x: 290, y: -5), control2: CGPoint(x: 355, y: -50))
        p.closeSubpath()
        return p
    }()

    static let fins: [Path] = [CGFloat(-1), 1].map { s in
        func X(_ x: CGFloat) -> CGFloat { 450 + s * x }
        var p = Path()
        p.move(to: CGPoint(x: X(440), y: 640))
        p.addLine(to: CGPoint(x: X(560), y: 980))
        p.addQuadCurve(to: CGPoint(x: X(540), y: 1060), control: CGPoint(x: X(580), y: 1050))
        p.addLine(to: CGPoint(x: X(440), y: 1030))
        p.closeSubpath()
        return p
    }

    static let seams: Path = {
        var p = Path()
        for y in stride(from: CGFloat(100), through: 1300, by: 130) { p.move(to: CGPoint(x: -20, y: y)); p.addLine(to: CGPoint(x: 920, y: y)) }
        for x in stride(from: CGFloat(70), through: 900, by: 190) { p.move(to: CGPoint(x: x, y: -60)); p.addLine(to: CGPoint(x: x, y: 1360)) }
        return p
    }()

    static let rivets: Path = {
        var p = Path()
        for y in stride(from: CGFloat(100), through: 1300, by: 130) {
            for x in stride(from: CGFloat(-5), through: 905, by: 24) { p.addEllipse(in: CGRect(x: x - 2, y: y + 6, width: 4, height: 4)) }
        }
        return p
    }()

    static let verticalCorridors = Deck.corridors.filter { $0.height > $0.width }
    static let horizontalCorridors = Deck.corridors.filter { $0.width >= $0.height }

    static func pattern(_ look: Look, in r: CGRect) -> Path {
        var p = Path()
        switch look.pattern {
        case .checker:
            let s: CGFloat = 36
            for (j, y) in stride(from: r.minY, to: r.maxY, by: s).enumerated() {
                for (i, x) in stride(from: r.minX, to: r.maxX, by: s).enumerated() where (i + j).isMultiple(of: 2) {
                    p.addRect(CGRect(x: x, y: y, width: s, height: s))
                }
            }
        case .tiles:
            let s: CGFloat = 40
            for x in stride(from: r.minX + s, to: r.maxX, by: s) { p.addRect(CGRect(x: x - 1.5, y: r.minY, width: 3, height: r.height)) }
            for y in stride(from: r.minY + s, to: r.maxY, by: s) { p.addRect(CGRect(x: r.minX, y: y - 1.5, width: r.width, height: 3)) }
        case .plates:
            let w: CGFloat = 90, h: CGFloat = 60
            for (j, y) in stride(from: r.minY, to: r.maxY, by: h).enumerated() {
                p.addRect(CGRect(x: r.minX, y: y - 2, width: r.width, height: 4))
                let off = j.isMultiple(of: 2) ? 0 : w / 2
                for x in stride(from: r.minX + off, to: r.maxX, by: w) { p.addRect(CGRect(x: x - 2, y: y, width: 4, height: h)) }
            }
        case .grate:
            for x in stride(from: r.minX - r.height, to: r.maxX, by: 14) {
                var l = Path()
                l.move(to: CGPoint(x: x, y: r.maxY)); l.addLine(to: CGPoint(x: x + r.height, y: r.minY))
                p.addPath(l.strokedPath(StrokeStyle(lineWidth: 3)))
            }
        }
        return p
    }

    static let floors: [(rect: CGRect, look: Look, pattern: Path)] =
        Deck.corridors.map { ($0, corridorLook, pattern(corridorLook, in: $0).intersection(Path($0))) }
        + Deck.rooms.map { r in let l = looks[r.name] ?? corridorLook; return (r.rect, l, pattern(l, in: r.rect).intersection(Path(r.rect))) }

    static let wallOuterPath: Path = {
        var p = Path()
        for r in Deck.walkable { p.addRoundedRect(in: r.insetBy(dx: -14, dy: -14), cornerSize: CGSize(width: 16, height: 16)) }
        return p
    }()

    static let wallInnerPath: Path = {
        var p = Path()
        for r in Deck.walkable { p.addRect(r) }
        return p
    }()

    /// Subtracts covered spans from a 1-D range.
    static func spans(_ a: ClosedRange<CGFloat>, minus cuts: [ClosedRange<CGFloat>]) -> [ClosedRange<CGFloat>] {
        var out = [a]
        for c in cuts {
            out = out.flatMap { s -> [ClosedRange<CGFloat>] in
                guard c.overlaps(s) else { return [s] }
                var r: [ClosedRange<CGFloat>] = []
                if c.lowerBound > s.lowerBound { r.append(s.lowerBound...c.lowerBound) }
                if c.upperBound < s.upperBound { r.append(c.upperBound...s.upperBound) }
                return r
            }
        }
        return out.filter { $0.upperBound - $0.lowerBound > 4 }
    }

    /// Back-wall segments (3/4 view): along the top edge of every room and horizontal corridor, broken by doorways.
    static let walls: [(rect: CGRect, look: Look, tint: Color?)] = {
        var out: [(CGRect, Look, Color?)] = []
        for room in Deck.rooms {
            let r = room.rect, look = looks[room.name] ?? corridorLook
            let doors = verticalCorridors.filter { $0.minY < r.minY && $0.maxY > r.minY }.map { $0.minX...$0.maxX }
            for s in spans(r.minX...r.maxX, minus: doors) {
                out.append((CGRect(x: s.lowerBound, y: r.minY, width: s.upperBound - s.lowerBound, height: wallH), look, room.tint))
            }
        }
        for c in horizontalCorridors {
            let cuts = (Deck.rooms.map(\.rect) + verticalCorridors).filter { $0.minY <= c.minY && $0.maxY > c.minY }.map { $0.minX...$0.maxX }
            for s in spans(c.minX...c.maxX, minus: cuts) {
                out.append((CGRect(x: s.lowerBound, y: c.minY, width: s.upperBound - s.lowerBound, height: 20), corridorLook, nil))
            }
        }
        return out
    }()

    /// Hazard thresholds where corridors meet rooms.
    static let doors: [CGRect] = {
        var out: [CGRect] = []
        for c in Deck.corridors {
            for r in Deck.rooms.map(\.rect) where c.intersects(r) {
                if c.height > c.width {
                    if c.minY < r.minY { out.append(CGRect(x: c.minX, y: r.minY - 5, width: c.width, height: 10)) }
                    if c.maxY > r.maxY { out.append(CGRect(x: c.minX, y: r.maxY - 5, width: c.width, height: 10)) }
                } else {
                    if c.minX < r.minX { out.append(CGRect(x: r.minX - 5, y: c.minY, width: 10, height: c.height)) }
                    if c.maxX > r.maxX { out.append(CGRect(x: r.maxX - 5, y: c.minY, width: 10, height: c.height)) }
                }
            }
        }
        return out
    }()

    static let doorBasePath: Path = {
        var p = Path()
        for d in doors { p.addRect(d) }
        return p
    }()

    static let doorStripesPath: Path = {
        var out = Path()
        for d in doors {
            var stripes = Path()
            let long = max(d.width, d.height)
            for k in stride(from: CGFloat(-20), to: long + 20, by: 16) {
                var s = Path()
                if d.width > d.height {
                    s.addLines([CGPoint(x: d.minX + k, y: d.maxY), CGPoint(x: d.minX + k + 10, y: d.minY),
                                CGPoint(x: d.minX + k + 18, y: d.minY), CGPoint(x: d.minX + k + 8, y: d.maxY)])
                } else {
                    s.addLines([CGPoint(x: d.minX, y: d.minY + k), CGPoint(x: d.maxX, y: d.minY + k + 10),
                                CGPoint(x: d.maxX, y: d.minY + k + 18), CGPoint(x: d.minX, y: d.minY + k + 8)])
                }
                s.closeSubpath()
                stripes.addPath(s)
            }
            out.addPath(stripes.intersection(Path(d)))
        }
        return out
    }()

    static let staticCables: [(path: Path, color: Color)] = [
        (cablePath([CGPoint(x: 200, y: 885), CGPoint(x: 190, y: 960), CGPoint(x: 120, y: 980), CGPoint(x: 60, y: 1030)]), Theme.red),
        (cablePath([CGPoint(x: 250, y: 885), CGPoint(x: 260, y: 990), CGPoint(x: 200, y: 1035)]), Theme.amber),
        (cablePath([CGPoint(x: 85, y: 440), CGPoint(x: 70, y: 390), CGPoint(x: 110, y: 365)]), Theme.cyan),
    ]

    private static func cablePath(_ pts: [CGPoint]) -> Path {
        var p = Path()
        p.move(to: pts[0])
        for i in 1..<pts.count {
            let a = pts[i - 1], b = pts[i]
            p.addQuadCurve(to: b, control: CGPoint(x: (a.x + b.x) / 2 + (b.y - a.y) * 0.25, y: (a.y + b.y) / 2 - (b.x - a.x) * 0.25))
        }
        return p
    }

    static func exterior(_ ctx: GraphicsContext, t: Double, beta: Double) {
        // Engine plumes grow with ship speed.
        for (i, x) in [CGFloat(345), 450, 555].enumerated() {
            for (k, c) in [Theme.orange, Theme.amber, Theme.snow].enumerated() {
                let w = CGFloat(34 - k * 9)
                let len = CGFloat(40 + 230 * beta) * CGFloat(1 - Double(k) * 0.28) * CGFloat(0.9 + 0.1 * sin(t * 28 + Double(i * 3 + k)))
                var f = Path()
                f.move(to: CGPoint(x: x - w, y: 1360))
                f.addQuadCurve(to: CGPoint(x: x, y: 1360 + len), control: CGPoint(x: x - w, y: 1360 + len * 0.5))
                f.addQuadCurve(to: CGPoint(x: x + w, y: 1360), control: CGPoint(x: x + w, y: 1360 + len * 0.5))
                k == 0 ? Art.inked(ctx, f, c, line: 4) : ctx.fill(f, with: .color(c))
            }
            var nozzle = Path()
            nozzle.move(to: CGPoint(x: x - 30, y: 1330)); nozzle.addLine(to: CGPoint(x: x + 30, y: 1330))
            nozzle.addLine(to: CGPoint(x: x + 42, y: 1366)); nozzle.addLine(to: CGPoint(x: x - 42, y: 1366)); nozzle.closeSubpath()
            Art.inked(ctx, nozzle, Color(hex: 0x6B7699), line: 5)
        }
        for f in fins { Art.inked(ctx, f, Theme.red, line: 6) }
        for i in fins.indices {
            let tip = CGPoint(x: i == 0 ? -95 : 995, y: 1035)
            let on = sin(t * 3 + Double(i) * .pi) > 0.3
            Art.inked(ctx, Art.circle(tip, 9), on ? (i == 0 ? Theme.red : Theme.green) : Theme.panelHi, line: 3)
        }
        ctx.fill(hull, with: .color(Color(hex: 0x4F5C80)))
        ctx.drawLayer { l in
            l.clip(to: hull)
            l.stroke(seams, with: .color(Theme.ink.opacity(0.22)), lineWidth: 3)
            l.fill(rivets, with: .color(Theme.ink.opacity(0.18)))
            l.fill(Path(CGRect(x: 650, y: -60, width: 300, height: 1420)), with: .color(Theme.ink.opacity(0.12)))   // side shading
        }
        ctx.stroke(hull, with: .color(Theme.ink), style: StrokeStyle(lineWidth: 7, lineJoin: .round))
    }

    static func interior(_ ctx: GraphicsContext, t: Double) {
        // Wall mass (seen from above) and its outline; inner outlines get covered by later fills.
        ctx.stroke(wallOuterPath, with: .color(Theme.ink), lineWidth: 6)
        ctx.fill(wallOuterPath, with: .color(Color(hex: 0x2E3654)))
        ctx.stroke(wallInnerPath, with: .color(Theme.ink), lineWidth: 6)
        // Floors: corridors first, rooms on top so doorways open cleanly (pre-clipped, zero offscreen layers).
        for f in floors {
            ctx.fill(Path(f.rect), with: .color(f.look.floor))
            ctx.fill(f.pattern, with: .color(f.look.seam))
        }
        // Doorway hazard strips (pre-clipped into two single paths).
        ctx.fill(doorBasePath, with: .color(Theme.amber))
        ctx.fill(doorStripesPath, with: .color(Theme.ink))
        // Back walls with a lit cap, panel seams, accent stripe and baseboard.
        var allSeams = Path(), allEdges = Path()
        for w in walls {
            let r = w.rect
            ctx.fill(Path(r), with: .color(w.look.wall))
            ctx.fill(Path(CGRect(x: r.minX, y: r.minY, width: r.width, height: 7)), with: .color(.white.opacity(0.18)))
            if let tint = w.tint { ctx.fill(Path(CGRect(x: r.minX, y: r.minY + 13, width: r.width, height: 4)), with: .color(tint.opacity(0.9))) }
            for x in stride(from: r.minX + 44, to: r.maxX - 10, by: 44) { allSeams.move(to: CGPoint(x: x, y: r.minY + 7)); allSeams.addLine(to: CGPoint(x: x, y: r.maxY)) }
            ctx.fill(Path(CGRect(x: r.minX, y: r.maxY - 5, width: r.width, height: 5)), with: .color(Theme.ink.opacity(0.45)))
            allEdges.move(to: CGPoint(x: r.minX, y: r.minY)); allEdges.addLine(to: CGPoint(x: r.minX, y: r.maxY))
            allEdges.move(to: CGPoint(x: r.maxX, y: r.minY)); allEdges.addLine(to: CGPoint(x: r.maxX, y: r.maxY))
            allEdges.move(to: CGPoint(x: r.minX, y: r.maxY)); allEdges.addLine(to: CGPoint(x: r.maxX, y: r.maxY))
        }
        ctx.stroke(allSeams, with: .color(Theme.ink.opacity(0.3)), lineWidth: 2)
        ctx.stroke(allEdges, with: .color(Theme.ink), lineWidth: 3)
        // Cockpit window across the navigation wall.
        let win = CGRect(x: 360, y: 44, width: 180, height: 22)
        Art.inked(ctx, Path(roundedRect: win, cornerRadius: 8), Theme.bg, line: 3)
        ctx.drawLayer { l in
            l.clip(to: Path(roundedRect: win, cornerRadius: 8))
            var stars = Path()
            for i in 0..<14 {
                let x = win.minX + CGFloat((Double(i) * 37 + t * 40).truncatingRemainder(dividingBy: Double(win.width)))
                let y = win.minY + CGFloat(4 + (i * 7) % 15)
                stars.addEllipse(in: CGRect(x: x - 1.4, y: y - 1.4, width: 2.8, height: 2.8))
            }
            l.fill(stars, with: .color(Theme.snow))
            l.fill(Path(CGRect(x: win.minX + 20, y: win.minY, width: 14, height: win.height)), with: .color(.white.opacity(0.12)))
        }
        // Room names stencilled on the floor.
        for room in Deck.rooms {
            ctx.draw(Text(room.name).font(Theme.display(15)).foregroundColor(Theme.ink.opacity(0.32)),
                     at: CGPoint(x: room.rect.midX, y: room.rect.maxY - 18))
        }
        // Floor cables in electrical / comms.
        for c in staticCables {
            ctx.stroke(c.path, with: .color(Theme.ink), style: StrokeStyle(lineWidth: 9, lineCap: .round))
            ctx.stroke(c.path, with: .color(c.color), style: StrokeStyle(lineWidth: 5, lineCap: .round))
        }
    }

    // MARK: Props (depth-sorted with the astronaut)

    static func props(t: Double) -> [(y: CGFloat, draw: (GraphicsContext) -> Void)] {
        var out: [(CGFloat, (GraphicsContext) -> Void)] = []
        // Navigation: two pilot chairs facing the window.
        for x in [CGFloat(385), 515] { out.append((150, { chair($0, at: CGPoint(x: x, y: 150), tint: Theme.violet) })) }
        // Comms: satellite dish and wall monitors.
        out.append((470, { dish($0, at: CGPoint(x: 85, y: 452), t: t) }))
        for x in [CGFloat(175), 235] { out.append((300, { monitor($0, CGRect(x: x, y: 303, width: 48, height: 22), tint: Theme.orange, t: t) })) }
        // Shields: generator dome.
        out.append((480, { generator($0, at: CGPoint(x: 805, y: 450), t: t) }))
        for x in [CGFloat(640), 695] { out.append((300, { monitor($0, CGRect(x: x, y: 303, width: 46, height: 22), tint: Theme.cyan, t: t) })) }
        // Core: warning beacons on the wall.
        for x in [CGFloat(345), 555] { out.append((530, { beacon($0, at: CGPoint(x: x, y: 548), t: t) })) }
        // Electrical: breaker cabinets.
        for x in [CGFloat(180), 232] { out.append((880, { cabinet($0, CGRect(x: x, y: 842, width: 44, height: 46)) })) }
        // Cargo: crates and barrels.
        for r in [CGRect(x: 792, y: 870, width: 50, height: 50), CGRect(x: 800, y: 985, width: 46, height: 46), CGRect(x: 748, y: 996, width: 40, height: 40)] {
            out.append((r.maxY, { crate($0, r) }))
        }
        for p in [CGPoint(x: 640, y: 1025), CGPoint(x: 672, y: 1030)] { out.append((p.y + 14, { barrel($0, at: p) })) }
        // Reactor: two coolant tanks.
        for (i, x) in [CGFloat(360), 540].enumerated() { out.append((1215, { tank($0, at: CGPoint(x: x, y: 1170), t: t + Double(i)) })) }
        return out
    }

    static func chair(_ ctx: GraphicsContext, at c: CGPoint, tint: Color) {
        Art.inked(ctx, Path(roundedRect: CGRect(x: c.x - 20, y: c.y - 6, width: 40, height: 16), cornerRadius: 6), Color(hex: 0x2E3654))
        Art.inked(ctx, Path(roundedRect: CGRect(x: c.x - 16, y: c.y - 34, width: 32, height: 32), cornerRadius: 10), tint)
        ctx.fill(Path(roundedRect: CGRect(x: c.x - 9, y: c.y - 29, width: 18, height: 5), cornerRadius: 2.5), with: .color(.white.opacity(0.35)))
    }

    static func dish(_ ctx: GraphicsContext, at c: CGPoint, t: Double) {
        Art.inked(ctx, Path(roundedRect: CGRect(x: c.x - 8, y: c.y - 4, width: 16, height: 22), cornerRadius: 3), Theme.panelHi)
        var d = ctx
        d.translateBy(x: c.x, y: c.y - 8)
        d.rotate(by: .radians(sin(t * 0.7) * 0.4))
        Art.inked(d, Path(ellipseIn: CGRect(x: -30, y: -22, width: 60, height: 40)), Theme.metal, line: 3.5)
        d.stroke(Path(ellipseIn: CGRect(x: -18, y: -13, width: 36, height: 23)), with: .color(Theme.ink.opacity(0.3)), lineWidth: 2)
        var stalk = Path(); stalk.move(to: CGPoint(x: 0, y: -2)); stalk.addLine(to: CGPoint(x: 0, y: -26))
        d.stroke(stalk, with: .color(Theme.ink), lineWidth: 3)
        Art.inked(d, Art.circle(CGPoint(x: 0, y: -28), 5), Theme.red, line: 2.5)
    }

    static func monitor(_ ctx: GraphicsContext, _ r: CGRect, tint: Color, t: Double) {
        Art.inked(ctx, Path(roundedRect: r, cornerRadius: 4), Theme.screen, line: 3)
        for i in 0..<3 {
            let w = (r.width - 12) * CGFloat(0.4 + 0.5 * abs(sin(t * 1.7 + Double(i) * 1.3 + Double(r.minX))))
            ctx.fill(Path(CGRect(x: r.minX + 6, y: r.minY + 5 + CGFloat(i) * 5, width: w, height: 3)), with: .color(tint))
        }
    }

    static func generator(_ ctx: GraphicsContext, at c: CGPoint, t: Double) {
        Art.inked(ctx, Hexagon().path(in: CGRect(x: c.x - 42, y: c.y - 14, width: 84, height: 40)), Theme.panelHi, line: 3.5)
        var dome = Path()
        dome.addArc(center: CGPoint(x: c.x, y: c.y + 4), radius: 30, startAngle: .degrees(180), endAngle: .degrees(360), clockwise: false)
        dome.closeSubpath()
        Art.inked(ctx, dome, Theme.cyan, line: 3.5)
        ctx.fill(Path(ellipseIn: CGRect(x: c.x - 18, y: c.y - 20, width: 12, height: 8)), with: .color(.white.opacity(0.6)))
        for i in 0..<3 {
            let a = t * 2 + Double(i) * 2.09
            let p = CGPoint(x: c.x + CGFloat(cos(a)) * 34, y: c.y + 6 + CGFloat(sin(a)) * 12)
            Art.inked(ctx, Art.circle(p, 4), Theme.snow, line: 2)
        }
    }

    static func beacon(_ ctx: GraphicsContext, at c: CGPoint, t: Double) {
        let on = sin(t * 5) > 0
        Art.inked(ctx, Path(roundedRect: CGRect(x: c.x - 11, y: c.y - 4, width: 22, height: 10), cornerRadius: 3), Theme.panelHi, line: 2.5)
        var dome = Path()
        dome.addArc(center: CGPoint(x: c.x, y: c.y - 4), radius: 9, startAngle: .degrees(180), endAngle: .degrees(360), clockwise: false)
        dome.closeSubpath()
        Art.inked(ctx, dome, on ? Theme.red : Color(hex: 0x7A2B35), line: 2.5)
        if on { ctx.fill(Art.circle(CGPoint(x: c.x - 3, y: c.y - 8), 2.5), with: .color(.white.opacity(0.8))) }
    }

    static func cabinet(_ ctx: GraphicsContext, _ r: CGRect) {
        Art.inked(ctx, Path(roundedRect: r, cornerRadius: 5), Color(hex: 0x9AA3BA), line: 3)
        ctx.fill(Path(CGRect(x: r.minX + 4, y: r.maxY - 10, width: r.width - 8, height: 6)), with: .color(Theme.ink.opacity(0.25)))
        var bolt = Path()
        let m = CGPoint(x: r.midX, y: r.minY + 18)
        bolt.addLines([CGPoint(x: m.x + 3, y: m.y - 10), CGPoint(x: m.x - 6, y: m.y + 2), CGPoint(x: m.x, y: m.y + 2),
                       CGPoint(x: m.x - 3, y: m.y + 11), CGPoint(x: m.x + 6, y: m.y - 2), CGPoint(x: m.x, y: m.y - 2)])
        bolt.closeSubpath()
        Art.inked(ctx, bolt, Theme.amber, line: 2)
    }

    static func crate(_ ctx: GraphicsContext, _ r: CGRect) {
        Art.inked(ctx, Path(roundedRect: r, cornerRadius: 4), Color(hex: 0xD08A45), line: 3.5)
        ctx.fill(Path(CGRect(x: r.minX + 2, y: r.minY + 2, width: r.width - 4, height: r.height * 0.22)), with: .color(.white.opacity(0.2)))
        var x = Path()
        x.move(to: CGPoint(x: r.minX + 6, y: r.minY + 6)); x.addLine(to: CGPoint(x: r.maxX - 6, y: r.maxY - 6))
        x.move(to: CGPoint(x: r.maxX - 6, y: r.minY + 6)); x.addLine(to: CGPoint(x: r.minX + 6, y: r.maxY - 6))
        ctx.stroke(x, with: .color(Theme.ink.opacity(0.45)), style: StrokeStyle(lineWidth: 3, lineCap: .round))
        ctx.stroke(Path(roundedRect: r, cornerRadius: 4), with: .color(Theme.ink), lineWidth: 3.5)
    }

    static func barrel(_ ctx: GraphicsContext, at c: CGPoint) {
        Art.inked(ctx, Path(roundedRect: CGRect(x: c.x - 14, y: c.y - 18, width: 28, height: 32), cornerRadius: 6), Theme.green, line: 3)
        Art.inked(ctx, Path(ellipseIn: CGRect(x: c.x - 14, y: c.y - 24, width: 28, height: 12)), Color(hex: 0x7BE8B0), line: 3)
        ctx.fill(Path(CGRect(x: c.x - 13, y: c.y - 2, width: 26, height: 4)), with: .color(Theme.ink.opacity(0.35)))
    }

    static func tank(_ ctx: GraphicsContext, at c: CGPoint, t: Double) {
        let body = CGRect(x: c.x - 28, y: c.y - 44, width: 56, height: 84)
        Art.inked(ctx, Path(roundedRect: body, cornerRadius: 14), Color(hex: 0x1C3D3F), line: 3.5)
        let level = body.minY + 22 + CGFloat(sin(t * 1.2)) * 4
        ctx.drawLayer { l in
            l.clip(to: Path(roundedRect: body.insetBy(dx: 5, dy: 10), cornerRadius: 10))
            l.fill(Path(CGRect(x: body.minX, y: level, width: body.width, height: body.maxY - level)), with: .color(Theme.green))
            for i in 0..<4 {
                let y = body.maxY - CGFloat((t * 30 + Double(i) * 21).truncatingRemainder(dividingBy: Double(body.maxY - level)))
                l.fill(Art.circle(CGPoint(x: body.minX + 14 + CGFloat(i * 9), y: y), 3), with: .color(.white.opacity(0.6)))
            }
            l.fill(Path(CGRect(x: body.minX + 10, y: body.minY, width: 7, height: body.height)), with: .color(.white.opacity(0.25)))
        }
        for y in [body.minY - 2, body.maxY - 10] {
            Art.inked(ctx, Path(roundedRect: CGRect(x: body.minX - 4, y: y, width: body.width + 8, height: 12), cornerRadius: 4), Theme.metal, line: 3)
        }
    }

    // MARK: Consoles and the charge

    static func highlight(_ ctx: GraphicsContext, _ p: Path, t: Double) {
        ctx.stroke(p, with: .color(Theme.ink), style: StrokeStyle(lineWidth: 12, lineJoin: .round))
        ctx.stroke(p, with: .color(Theme.amber.opacity(0.75 + 0.25 * sin(t * 8))), style: StrokeStyle(lineWidth: 7, lineJoin: .round))
    }

    static func wallConsole(_ ctx: GraphicsContext, room: Deck.Room, module m: Module, ok: Bool, near: Bool, t: Double) {
        let x = room.console.x, top = room.rect.minY
        let screen = CGRect(x: x - 30, y: top + 2, width: 60, height: 30)
        let desk = CGRect(x: x - 36, y: top + 28, width: 72, height: 18)
        if near {
            var both = Path(roundedRect: screen.insetBy(dx: -3, dy: -3), cornerRadius: 8)
            both.addRoundedRect(in: desk.insetBy(dx: -3, dy: -3), cornerSize: CGSize(width: 7, height: 7))
            highlight(ctx, both, t: t)
        }
        Art.inked(ctx, Path(roundedRect: screen, cornerRadius: 6), Theme.screen, line: 3)
        screenFace(ctx, screen, tint: ok ? Theme.green : room.tint, symbol: ok ? "checkmark" : m.icon, t: t)
        Art.inked(ctx, Path(roundedRect: desk, cornerRadius: 5), Theme.metal, line: 3)
        ctx.fill(Path(CGRect(x: desk.minX + 3, y: desk.maxY - 7, width: desk.width - 6, height: 4)), with: .color(Theme.ink.opacity(0.2)))
        for i in 0..<4 {
            let on = !ok && sin(t * 3 + Double(i)) > 0
            ctx.fill(Path(roundedRect: CGRect(x: desk.minX + 10 + CGFloat(i) * 14, y: desk.minY + 4, width: 9, height: 5), cornerRadius: 2),
                     with: .color(ok ? Theme.green : on ? Theme.amber : Theme.ink.opacity(0.35)))
        }
    }

    static func standConsole(_ ctx: GraphicsContext, at c: CGPoint, tint: Color, module m: Module, ok: Bool, near: Bool, t: Double) {
        let base = CGRect(x: c.x - 34, y: c.y - 6, width: 68, height: 22)
        let screen = CGRect(x: c.x - 30, y: c.y - 36, width: 60, height: 32)
        if near {
            var both = Path(roundedRect: screen.insetBy(dx: -3, dy: -3), cornerRadius: 8)
            both.addRoundedRect(in: base.insetBy(dx: -3, dy: -3), cornerSize: CGSize(width: 7, height: 7))
            highlight(ctx, both, t: t)
        }
        Art.inked(ctx, Path(roundedRect: base, cornerRadius: 6), Theme.metal, line: 3)
        Art.inked(ctx, Path(roundedRect: screen, cornerRadius: 6), Theme.screen, line: 3)
        screenFace(ctx, screen, tint: ok ? Theme.green : tint, symbol: ok ? "checkmark" : m.icon, t: t)
    }

    static func screenFace(_ ctx: GraphicsContext, _ r: CGRect, tint: Color, symbol: String, t: Double) {
        ctx.fill(Path(roundedRect: r.insetBy(dx: 4, dy: 4), cornerRadius: 3), with: .color(tint.opacity(0.22 + 0.08 * sin(t * 3))))
        ctx.draw(Text(Image(systemName: symbol)).font(.system(size: 16, weight: .black)).foregroundColor(tint), at: CGPoint(x: r.midX, y: r.midY))
    }

    /// The singularity charge on its pedestal in the core room.
    static func charge(_ ctx: GraphicsContext, at c: CGPoint, t: Double, urgency: Double, solved: Set<Module>, near: Bool) {
        let beat = 0.5 + 0.5 * sin(t * (3 + 9 * urgency))
        // Hazard ring on the floor.
        let ring = Art.circle(c, 96)
        ctx.stroke(ring, with: .color(Theme.ink), lineWidth: 16)
        ctx.stroke(ring, with: .color(Theme.amber), style: StrokeStyle(lineWidth: 10, dash: [16, 14], dashPhase: CGFloat(t * 12)))
        if near { highlight(ctx, Art.circle(c, 106), t: t) }
        // Pedestal and lock lamps.
        Art.inked(ctx, Hexagon().path(in: CGRect(x: c.x - 64, y: c.y - 30, width: 128, height: 74)), Color(hex: 0x39405E), line: 4)
        Art.inked(ctx, Hexagon().path(in: CGRect(x: c.x - 52, y: c.y - 26, width: 104, height: 56)), Theme.panelHi, line: 3)
        for (i, m) in Module.allCases.enumerated() {
            let a = Double.pi * (0.15 + 0.7 * Double(i) / 4)
            let p = CGPoint(x: c.x - CGFloat(cos(a)) * 44, y: c.y + 6 + CGFloat(sin(a)) * 18)
            Art.inked(ctx, Art.circle(p, 6), solved.contains(m) ? Theme.green : Theme.red.opacity(0.55 + 0.45 * beat), line: 2.5)
        }
        // Sphere with the singularity swirling inside.
        let o = CGPoint(x: c.x, y: c.y - 22), r: CGFloat = 34
        Art.inked(ctx, Art.circle(o, r), Color(hex: 0x1B1238), line: 4)
        ctx.drawLayer { l in
            l.clip(to: Art.circle(o, r - 2))
            for i in 0..<3 {
                var arc = Path()
                let s = t * Double(i + 1) * (i % 2 == 0 ? 1.4 : -1.1)
                arc.addArc(center: o, radius: CGFloat(10 + i * 8), startAngle: .radians(s), endAngle: .radians(s + 3.6), clockwise: false)
                l.stroke(arc, with: .color([Theme.violet, Theme.pink, Theme.cyan][i]), style: StrokeStyle(lineWidth: 4, lineCap: .round))
            }
            l.fill(Art.circle(o, CGFloat(5 + 4 * beat)), with: .color(Theme.red))
        }
        var gloss = Path()
        gloss.addArc(center: o, radius: r - 8, startAngle: .degrees(195), endAngle: .degrees(250), clockwise: false)
        ctx.stroke(gloss, with: .color(.white.opacity(0.75)), style: StrokeStyle(lineWidth: 5, lineCap: .round))
        ctx.stroke(Art.circle(o, r), with: .color(Theme.ink), lineWidth: 4)
    }
}
