import SwiftUI
#if canImport(UIKit)
import UIKit
#endif

enum Dir: CaseIterable {
    case w, a, s, d
    var vector: CGVector {
        switch self {
        case .w: CGVector(dx: 0, dy: -1)
        case .a: CGVector(dx: -1, dy: 0)
        case .s: CGVector(dx: 0, dy: 1)
        case .d: CGVector(dx: 1, dy: 0)
        }
    }
}

enum Station: Hashable { case core, module(Module) }

/// Plan-view deck layout, in world points.
enum Deck {
    struct Room { let name: String; let rect: CGRect; let station: Station?; let console: CGPoint; let tint: Color }

    static let rooms: [Room] = [
        Room(name: "NAVIGATION", rect: CGRect(x: 330, y: 40, width: 240, height: 220), station: .module(.navigation),
             console: CGPoint(x: 450, y: 85), tint: Theme.violet),
        Room(name: "COMMS", rect: CGRect(x: 40, y: 300, width: 260, height: 200), station: .module(.comms),
             console: CGPoint(x: 120, y: 340), tint: Theme.orange),
        Room(name: "SHIELDS", rect: CGRect(x: 600, y: 300, width: 260, height: 200), station: .module(.shields),
             console: CGPoint(x: 780, y: 340), tint: Theme.cyan),
        Room(name: "CORE", rect: CGRect(x: 310, y: 530, width: 280, height: 260), station: .core,
             console: CGPoint(x: 450, y: 673), tint: Theme.red),
        Room(name: "ELECTRICAL", rect: CGRect(x: 40, y: 840, width: 260, height: 210), station: .module(.electrical),
             console: CGPoint(x: 120, y: 880), tint: Theme.amber),
        Room(name: "CARGO", rect: CGRect(x: 600, y: 840, width: 260, height: 210), station: nil,
             console: .zero, tint: Theme.metal),
        Room(name: "REACTOR", rect: CGRect(x: 310, y: 1090, width: 280, height: 210), station: .module(.reactor),
             console: CGPoint(x: 450, y: 1255), tint: Theme.green),
    ]
    // Corridors overlap rooms so the inset walk-zones stay connected.
    static let corridors: [CGRect] = [
        CGRect(x: 420, y: 210, width: 60, height: 370), CGRect(x: 420, y: 740, width: 60, height: 400),
        CGRect(x: 250, y: 370, width: 230, height: 60), CGRect(x: 420, y: 370, width: 230, height: 60),
        CGRect(x: 250, y: 915, width: 230, height: 60), CGRect(x: 420, y: 915, width: 230, height: 60),
    ]
    static let walkable = rooms.map(\.rect) + corridors
    static let hull: Path = {
        var p = Path()
        for r in walkable { p.addRoundedRect(in: r, cornerSize: CGSize(width: 18, height: 18)) }
        return p
    }()
    static let spawn = CGPoint(x: 450, y: 754)
    static let radius: CGFloat = 16
    static let footOffset: CGFloat = 12
    static let footRadius: CGFloat = 11

    enum Collider {
        case rect(CGRect)
        case ellipse(CGRect)

        func blocks(_ feet: CGPoint, pad: CGFloat) -> Bool {
            switch self {
            case .rect(let r):
                return r.insetBy(dx: -pad, dy: -pad).contains(feet)
            case .ellipse(let r):
                let rx = r.width / 2 + pad, ry = r.height / 2 + pad
                guard rx > 0, ry > 0 else { return false }
                let dx = (feet.x - r.midX) / rx, dy = (feet.y - r.midY) / ry
                return dx * dx + dy * dy < 1
            }
        }
    }

    /// Solid colliders for consoles, engines, furniture and props across all seven rooms.
    static let obstacles: [Collider] = [
        // Navigation: wall console + two pilot chairs
        .rect(CGRect(x: 414, y: 58, width: 72, height: 28)),
        .rect(CGRect(x: 365, y: 124, width: 40, height: 36)),
        .rect(CGRect(x: 495, y: 124, width: 40, height: 36)),
        // Comms: wall console + satellite dish
        .rect(CGRect(x: 84, y: 318, width: 72, height: 28)),
        .ellipse(CGRect(x: 56, y: 426, width: 58, height: 44)),
        // Shields: wall console + shield generator dome
        .rect(CGRect(x: 744, y: 318, width: 72, height: 28)),
        .ellipse(CGRect(x: 763, y: 426, width: 84, height: 50)),
        // Core: central singularity charge pedestal
        .ellipse(CGRect(x: 386, y: 638, width: 128, height: 76)),
        // Electrical: wall console + two breaker cabinets
        .rect(CGRect(x: 84, y: 858, width: 72, height: 28)),
        .rect(CGRect(x: 180, y: 856, width: 44, height: 32)),
        .rect(CGRect(x: 232, y: 856, width: 44, height: 32)),
        // Cargo: three crates + two barrels
        .rect(CGRect(x: 792, y: 878, width: 50, height: 42)),
        .rect(CGRect(x: 800, y: 993, width: 46, height: 38)),
        .rect(CGRect(x: 748, y: 1002, width: 40, height: 34)),
        .ellipse(CGRect(x: 626, y: 1010, width: 28, height: 28)),
        .ellipse(CGRect(x: 658, y: 1015, width: 28, height: 28)),
        // Reactor: two coolant tanks + stand console
        .rect(CGRect(x: 330, y: 1146, width: 60, height: 66)),
        .rect(CGRect(x: 510, y: 1146, width: 60, height: 66)),
        .rect(CGRect(x: 416, y: 1236, width: 68, height: 35)),
    ]

    static func walkable(_ p: CGPoint) -> Bool {
        guard walkable.contains(where: { $0.insetBy(dx: radius, dy: radius).contains(p) }) else { return false }
        let feet = CGPoint(x: p.x, y: p.y + footOffset)
        return !obstacles.contains { $0.blocks(feet, pad: footRadius) }
    }
}

@Observable final class Ship {
    static let speed: CGFloat = 230

    let bomb: Bomb
    var pos = Deck.spawn
    var facing = -Double.pi / 2
    var faceRight = true              // sprite flip; only changes on clear horizontal input
    var moving = false
    var keys: Set<Dir> = []            // hardware keyboard (simulator / Bluetooth keyboard)
    var stick = CGVector.zero          // touch joystick, magnitude 0...1
    var open: Station?
    private(set) var time = 0.0
    private(set) var earth = 0.0
    private(set) var remaining = Tuning.shipTime
    private(set) var strikes = 0
    private(set) var solved: Set<Module> = []
    private(set) var phase = MissionPhase.playing

    @ObservationIgnored private var rawEarth = 0.0
    @ObservationIgnored private var rawRemaining = Tuning.shipTime
    @ObservationIgnored var onImportantChange: (() -> Void)?

    init(bomb: Bomb) { self.bomb = bomb }

    var nearby: Station? {
        Deck.rooms.first { r in
            guard let s = r.station else { return false }
            return hypot(r.console.x - pos.x, r.console.y - pos.y) < (s == .core ? 120 : 80)
        }?.station
    }

    func tick(_ dt: Double, rate: Double) {
        if open == nil { time += dt }                        // pause background 60 Hz deck redraws while a console is open
        guard phase == .playing else { return }
        rawEarth += dt
        rawRemaining = max(0, rawRemaining - dt * rate)      // ship clock runs fast up close, slow far apart
        // Publish clock ticks at 10 Hz (matching "%02d:%04.1f") so HUD/overlays don't rebuild at 60 Hz.
        if Int(rawEarth * 10) != Int(earth * 10) { earth = rawEarth }
        if rawRemaining == 0 || Int(rawRemaining * 10) != Int(remaining * 10) { remaining = rawRemaining }
        if rawRemaining == 0 { finish(.timeout); return }
        guard open == nil else { if moving { moving = false }; return }

        var v = keys.reduce(CGVector.zero) { CGVector(dx: $0.dx + $1.vector.dx, dy: $0.dy + $1.vector.dy) }
        let keyLen = hypot(v.dx, v.dy)
        if keyLen > 0 { v = CGVector(dx: v.dx / keyLen, dy: v.dy / keyLen) } else { v = stick }   // both → unit-or-less vector
        let len = hypot(v.dx, v.dy)
        moving = len > 0.05
        guard moving else { return }
        facing = atan2(v.dy, v.dx)
        if abs(v.dx) > 0.15 { faceRight = v.dx > 0 }
        let step = Self.speed * dt * min(len, 1) / len
        let d = CGVector(dx: v.dx * step, dy: v.dy * step)
        let nx = CGPoint(x: pos.x + d.dx, y: pos.y)
        if Deck.walkable(nx) { pos = nx } else if abs(d.dx) >= abs(d.dy) { assist(alongX: true, d.dx) }
        let ny = CGPoint(x: pos.x, y: pos.y + d.dy)
        if Deck.walkable(ny) { pos = ny } else if abs(d.dy) > abs(d.dx) { assist(alongX: false, d.dy) }
    }

    /// Corner assist: blocked while pushing along one axis, ease sideways toward an opening within reach.
    private func assist(alongX: Bool, _ d: CGFloat) {
        for off in stride(from: CGFloat(2), through: 30, by: 2) {
            for sign in [CGFloat(-1), 1] {
                let probe = alongX ? CGPoint(x: pos.x + d, y: pos.y + sign * off) : CGPoint(x: pos.x + sign * off, y: pos.y + d)
                guard Deck.walkable(probe) else { continue }
                let shift = sign * min(abs(d), off)
                let p = alongX ? CGPoint(x: pos.x, y: pos.y + shift) : CGPoint(x: pos.x + shift, y: pos.y)
                if Deck.walkable(p) { pos = p }
                return
            }
        }
    }

    func use() { if let s = nearby { keys = []; stick = .zero; open = s } }

    func solve(_ m: Module) {
        guard phase == .playing else { return }
        solved.insert(m)
        if solved.count == Module.allCases.count { finish(.won) } else { onImportantChange?() }
    }

    func strike() {
        guard phase == .playing else { return }
        strikes += 1
        if strikes >= Tuning.maxStrikes { finish(.overload) } else { onImportantChange?() }
    }

    func status(rate: Double) -> Status {
        Status(remaining: rawRemaining, rate: rate, earth: rawEarth, strikes: strikes, solved: solved, phase: phase)
    }

    private func finish(_ p: MissionPhase) {
        #if canImport(UIKit)
        UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil)
        #endif
        remaining = rawRemaining
        earth = rawEarth
        phase = p
        open = nil
        keys = []
        stick = .zero
        onImportantChange?()
    }
}
