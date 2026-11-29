import SwiftUI
#if canImport(UIKit)
import UIKit
#endif

/// Session coordinator: lobby, link, shared distance, game clock. One per app.
@Observable final class Mission {
    enum LinkState: Equatable { case idle, hosting(String), joining(String), connected, lost }

    var linkState = LinkState.idle
    private(set) var role: Role?
    private(set) var ship: Ship?
    private(set) var manual: Manual?
    var remote = Status()          // telemetry received by Mission Control
    private(set) var distance = 1.0
    /// True while UWB drives the distance; false = slider (debug placeholder). Kept in sync across both phones.
    private(set) var sensorRanging: Bool
    private(set) var rangingNote = ""
    /// UWB is compiled in, switched on in `RangingConfig` and supported by this phone.
    let uwbAvailable: Bool
    var page = 0                   // manual page open on Mission Control
    let glitch = GlitchField()

    var gamma: Double { Tuning.gamma(distance) }

    @ObservationIgnored private let link = PeerLink()
    @ObservationIgnored private let ranging: RangingProvider
    @ObservationIgnored private var rangingLive = false
    @ObservationIgnored private var hostRole = Role.astronaut
    @ObservationIgnored private var timer: Timer?
    @ObservationIgnored private var last = Date()
    @ObservationIgnored private var statusClock = 0.0
    @ObservationIgnored private var glitchClock = 0.0
    @ObservationIgnored private var alarmBeat = 0

    init() {
        #if canImport(NearbyInteraction)
        if RangingConfig.useUWB && UWBRanging.supported {
            ranging = UWBRanging()
        } else {
            ranging = SimulatedRanging()
        }
        #else
        ranging = SimulatedRanging()
        #endif
        uwbAvailable = !(ranging is SimulatedRanging)
        sensorRanging = uwbAvailable
        rangingNote = uwbAvailable ? "UWB: starts when the mission begins."
            : RangingConfig.useUWB ? "No UWB on this device: drag the slider to set the distance."
            : "Debug mode (RangingConfig.useUWB = false): drag the slider to set the distance."
        link.onEvent = { [weak self] in self?.handle($0) }
        #if canImport(NearbyInteraction)
        (ranging as? UWBRanging)?.sendToken = { [weak self] in self?.link.send(.uwbToken($0)) }
        #endif
        ranging.onDistance = { [weak self] d in
            guard let self, self.sensorRanging else { return }
            self.distance = min(max(d, Tuning.rangeSpan.lowerBound), Tuning.rangeSpan.upperBound)   // each phone measures locally
        }
        ranging.onStatus = { [weak self] in self?.rangingNote = $0 }
    }

    // MARK: Lobby

    func host(as role: Role) {
        hostRole = role
        let code = String((0..<4).map { _ in "ABCDEFGHJKLMNPQRSTUVWXYZ".randomElement()! })
        link.host(code: code)
        linkState = .hosting(code)
    }

    func join(code: String) {
        let c = code.uppercased().trimmingCharacters(in: .whitespaces)
        link.join(code: c)
        linkState = .joining(c)
    }

    func leave() {
        link.leave()
        stopRanging()
        #if canImport(UIKit)
        UIApplication.shared.isIdleTimerDisabled = false
        #endif
        timer?.invalidate(); timer = nil
        ship = nil; manual = nil; role = nil
        linkState = .idle
        Sound.shared.ambience(hum: 0, pitch: 1, crackle: 0)
    }

    func newMission() {
        let me = role ?? hostRole
        let seed = UInt64.random(in: 1...UInt64.max)
        begin(seed: seed, role: me)
        link.send(.start(seed: seed, senderRole: me))
        link.send(.distance(distance))
    }

    // MARK: Distance

    /// Slider input (debug placeholder); broadcast so both phones agree.
    func setDistance(_ d: Double) {
        distance = min(max(d, Tuning.rangeSpan.lowerBound), Tuning.rangeSpan.upperBound)
        link.send(.distance(distance))
    }

    /// Switches both phones between UWB and the slider.
    func useSensor(_ on: Bool, broadcast: Bool = true) {
        guard uwbAvailable || !on else { return }
        sensorRanging = on
        if broadcast { link.send(.sensor(on)) }
        if on { startRanging() } else { stopRanging(); rangingNote = "UWB off: drag the slider to set the distance." }
    }

    private func startRanging() {
        guard uwbAvailable, sensorRanging, !rangingLive else { return }
        rangingLive = true
        ranging.start()
    }

    private func stopRanging() {
        guard rangingLive else { return }
        rangingLive = false
        ranging.stop()
    }

    // MARK: Private

    private func handle(_ e: PeerLink.Event) {
        switch e {
        case .connected(let isHost):
            linkState = .connected
            if isHost { newMission() }
        case .disconnected:
            linkState = .lost
        case .message(.start(let seed, let sender)):
            linkState = .connected
            begin(seed: seed, role: sender.other)
        case .message(.distance(let d)):
            if !sensorRanging { distance = d }
        case .message(.sensor(let on)):
            useSensor(on && uwbAvailable, broadcast: false)
        case .message(.uwbToken(let data)):
            #if canImport(NearbyInteraction)
            (ranging as? UWBRanging)?.receive(token: data)
            #endif
        case .message(.status(let s)):
            remote = s
        }
    }

    private func begin(seed: UInt64, role r: Role) {
        let rules = Rulebook(seed: seed)
        role = r
        remote = Status()
        page = 0
        ship = r == .astronaut ? Ship(bomb: Bomb(rules: rules, seed: seed)) : nil
        manual = r == .control ? Manual(rules: rules) : nil
        startRanging()
        #if canImport(UIKit)
        UIApplication.shared.isIdleTimerDisabled = true      // UWB sessions pause if the screen locks
        #endif
        guard timer == nil else { return }
        last = Date()
        let t = Timer(timeInterval: 1 / 60, repeats: true) { [weak self] _ in self?.tick() }
        RunLoop.main.add(t, forMode: .common)   // keep ticking while the manual scrolls
        timer = t
    }

    /// Ambience follows the game: drive hum climbs with β on the ship, static crackles with signal decay
    /// at Mission Control; both phones beep every two seconds in the last minute.
    private func audio() {
        let status = ship?.status(gamma: gamma) ?? remote
        let playing = status.phase == .playing
        let beta = Tuning.beta(distance)
        Sound.shared.ambience(hum: ship != nil && playing ? 0.55 + 0.45 * beta : 0,
                              pitch: 1 + 1.4 * beta * beta,
                              crackle: manual != nil && playing ? Tuning.glitch(distance) / Tuning.maxGlitch : 0)
        let beat = Int(status.remaining / 2)
        if playing, status.remaining < 60, status.remaining > 0, beat != alarmBeat { Sound.play(.alarm) }
        alarmBeat = beat
    }

    private func tick() {
        let now = Date()
        let dt = min(now.timeIntervalSince(last), 0.1)
        last = now
        if let ship {
            ship.tick(dt, gamma: gamma)
            statusClock += dt
            if statusClock >= 0.2 { statusClock = 0; link.send(.status(ship.status(gamma: gamma))) }
        }
        audio()
        if let manual {
            glitchClock += dt
            if glitchClock >= Tuning.glitchRate {
                glitchClock = 0
                glitch.tick(range: manual.pages[safe: page]?.range ?? 0..<0, fraction: Tuning.glitch(distance))
            }
        }
    }
}
