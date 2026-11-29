import SwiftUI

/// A cockpit station the Astronaut can open: the charge status screen or one of the five lock consoles.
enum Station: Hashable { case core, module(Module) }

/// Astronaut-side game state: bomb, clocks, strikes, which console window is open.
@Observable final class Ship {
    let bomb: Bomb
    var open: Station?
    private(set) var time = 0.0
    /// Distance flown, in starfield units; speed follows β so the stars streak faster near c.
    private(set) var travel = 0.0
    private(set) var earth = 0.0
    private(set) var remaining = Tuning.shipTime
    private(set) var strikes = 0
    private(set) var solved: Set<Module> = []
    private(set) var phase = MissionPhase.playing

    init(bomb: Bomb) { self.bomb = bomb }

    func tick(_ dt: Double, gamma: Double) {
        time += dt
        let beta = (1 - 1 / (gamma * gamma)).squareRoot()
        travel += (0.4 + 75 * beta * beta) * dt
        guard phase == .playing else { return }
        earth += dt
        remaining = max(0, remaining - dt / gamma)     // dilated ship clock
        if remaining == 0 { finish(.timeout) }
    }

    func use(_ s: Station) { if phase == .playing { open = s } }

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

    func status(gamma: Double) -> Status {
        Status(remaining: remaining, gamma: gamma, earth: earth, strikes: strikes, solved: solved, phase: phase)
    }

    private func finish(_ p: MissionPhase) { phase = p; open = nil }
}
