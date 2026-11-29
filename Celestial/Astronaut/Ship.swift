import SwiftUI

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
             console: CGPoint(x: 450, y: 645), tint: Theme.red),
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
    static let spawn = CGPoint(x: 450, y: 740)
    static let radius: CGFloat = 16

    static func walkable(_ p: CGPoint) -> Bool { walkable.contains { $0.insetBy(dx: radius, dy: radius).contains(p) } }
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

    init(bomb: Bomb) { self.bomb = bomb }

    var nearby: Station? {
        Deck.rooms.first { r in
            guard let s = r.station else { return false }
            return hypot(r.console.x - pos.x, r.console.y - pos.y) < (s == .core ? 120 : 80)
        }?.station
    }

    func tick(_ dt: Double, rate: Double) {
        time += dt
        guard phase == .playing else { return }
        earth += dt
        remaining = max(0, remaining - dt * rate)      // ship clock runs fast up close, slow far apart
        if remaining == 0 { finish(.timeout); return }
        guard open == nil else { moving = false; return }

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
        if solved.count == Module.allCases.count { finish(.won) }
    }

    func strike() {
        guard phase == .playing else { return }
        strikes += 1
        if strikes >= Tuning.maxStrikes { finish(.overload) }
    }

    func status(rate: Double) -> Status {
        Status(remaining: remaining, rate: rate, earth: earth, strikes: strikes, solved: solved, phase: phase)
    }

    private func finish(_ p: MissionPhase) { phase = p; open = nil; keys = []; stick = .zero }
}
