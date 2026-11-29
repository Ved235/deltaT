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
    private(set) var peerUWBAvailable = true
    var bothHaveUWB: Bool { uwbAvailable && peerUWBAvailable }
    /// Horizontal angle (degrees) from this phone to partner; nil = no clear UWB line of sight.
    private(set) var localAzimuth: Double?
    /// Horizontal angle (degrees) reported by partner phone; nil = partner has no clear UWB line of sight.
    private(set) var peerAzimuth: Double?
    /// Debug alignment state used only when `sensorRanging == false` (slider mode).
    private(set) var debugAligned = true
    var page = 0                   // manual page open on Mission Control
    let glitch = GlitchField()

    var rate: Double { Tuning.clockRate(distance) }

    var localPhoneAligned: Bool {
        guard sensorRanging else { return debugAligned }
        guard let a = localAzimuth else { return false }
        return abs(a) <= Tuning.alignmentLimitDegrees
    }

    var peerPhoneAligned: Bool {
        guard sensorRanging else { return debugAligned }
        guard let a = peerAzimuth else { return false }
        return abs(a) <= Tuning.alignmentLimitDegrees
    }

    /// Forgiving alignment check: locks as soon as at least one phone measures the partner within ±45°
    /// and the other phone is either also within ±45° or only vertically outside its narrow AoA cone (`nil`).
    /// (In Landscape, an iPhone's UWB vertical antenna cone is rotated sideways and clips easily when tilted
    /// toward the player's face to read/type.)
    var phonesAligned: Bool {
        guard sensorRanging else { return debugAligned }
        let localExplicitlyOff = localAzimuth.map { abs($0) > Tuning.alignmentLimitDegrees } ?? false
        let peerExplicitlyOff = peerAzimuth.map { abs($0) > Tuning.alignmentLimitDegrees } ?? false
        if localExplicitlyOff || peerExplicitlyOff { return false }
        return localPhoneAligned || peerPhoneAligned
    }

    @ObservationIgnored private let link = PeerLink()
    @ObservationIgnored private let ranging: RangingProvider
    @ObservationIgnored private var hostRole = Role.astronaut
    @ObservationIgnored private var timer: Timer?
    @ObservationIgnored private var last = Date()
    @ObservationIgnored private var statusClock = 0.0
    @ObservationIgnored private var glitchClock = 0.0
    @ObservationIgnored private var nextAlarmUptime: TimeInterval?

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
        rangingNote = Self.defaultNote(uwbAvailable: uwbAvailable, peerHasUWB: true)
        link.onEvent = { [weak self] in self?.handle($0) }
        #if canImport(NearbyInteraction)
        (ranging as? UWBRanging)?.sendToken = { [weak self] in self?.link.send(.uwbToken($0)) }
        #endif
        ranging.onDistance = { [weak self] d in
            guard let self, self.sensorRanging else { return }
            self.distance = min(max(d, Tuning.rangeSpan.lowerBound), Tuning.rangeSpan.upperBound)   // each phone measures locally
        }
        ranging.onDirection = { [weak self] deg in
            guard let self, self.sensorRanging else { return }
            self.localAzimuth = deg
            self.link.send(.alignment(deg))
        }
        ranging.onStatus = { [weak self] in self?.rangingNote = $0 }
        ranging.onUnavailable = { [weak self] in
            guard let self else { return }
            let note = self.rangingNote
            self.useSensor(false, broadcast: true, customNote: note)
        }
    }

    private static func defaultNote(uwbAvailable: Bool, peerHasUWB: Bool) -> String {
        if !RangingConfig.useUWB { return "Debug mode (RangingConfig.useUWB = false): drag the slider to set the distance." }
        if !uwbAvailable { return "No UWB on this device: drag the slider to set the distance." }
        if !peerHasUWB { return "Partner device has no UWB: drag the slider to set the distance." }
        return "UWB: starts when the mission begins."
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
        remote = Status()
        distance = 1.0
        localAzimuth = nil
        peerAzimuth = nil
        debugAligned = true
        peerUWBAvailable = true
        sensorRanging = uwbAvailable
        rangingNote = Self.defaultNote(uwbAvailable: uwbAvailable, peerHasUWB: true)
        statusClock = 0; glitchClock = 0; nextAlarmUptime = nil
        glitch.reset()
        linkState = .idle
        Sound.shared.ambience(hum: 0, pitch: 1)
    }

    func newMission() {
        let me = role ?? hostRole
        let seed = UInt64.random(in: 1...UInt64.max)
        begin(seed: seed, role: me)
        link.send(.start(seed: seed, senderRole: me, senderHasUWB: uwbAvailable))
        link.send(.distance(distance))
        link.send(.alignment(localAzimuth))
    }

    // MARK: Distance & Alignment

    /// Slider input (debug placeholder); broadcast so both phones agree.
    func setDistance(_ d: Double) {
        distance = min(max(d, Tuning.rangeSpan.lowerBound), Tuning.rangeSpan.upperBound)
        link.send(.distance(distance))
    }

    func setDebugAligned(_ on: Bool) {
        debugAligned = on
        link.send(.debugAlign(on))
    }

    /// Switches both phones between UWB and the slider.
    func useSensor(_ on: Bool, broadcast: Bool = true, customNote: String? = nil) {
        let actual = on && bothHaveUWB
        sensorRanging = actual
        if broadcast { link.send(.sensor(actual)) }
        if actual {
            startRanging()
        } else {
            stopRanging()
            localAzimuth = nil
            peerAzimuth = nil
            rangingNote = customNote ?? (bothHaveUWB
                ? "UWB off: drag the slider to set the distance."
                : Self.defaultNote(uwbAvailable: uwbAvailable, peerHasUWB: peerUWBAvailable))
        }
    }

    private func startRanging() {
        guard bothHaveUWB, sensorRanging, !ranging.isRunning else { return }
        ranging.start()
    }

    private func stopRanging() {
        guard ranging.isRunning else { return }
        ranging.stop()
    }

    // MARK: Private

    private func handle(_ e: PeerLink.Event) {
        switch e {
        case .connected(let isHost):
            linkState = .connected
            link.send(.capabilities(hasUWB: uwbAvailable))
            if isHost { newMission() }
        case .disconnected:
            linkState = .lost
            stopRanging()
            localAzimuth = nil
            peerAzimuth = nil
            Sound.shared.ambience(hum: 0, pitch: 1)
        case .message(.capabilities(let hasUWB)):
            applyPeerUWB(hasUWB)
        case .message(.start(let seed, let sender, let senderHasUWB)):
            linkState = .connected
            applyPeerUWB(senderHasUWB)
            begin(seed: seed, role: sender.other)
            link.send(.alignment(localAzimuth))
        case .message(.distance(let d)):
            if !sensorRanging { distance = min(max(d, Tuning.rangeSpan.lowerBound), Tuning.rangeSpan.upperBound) }
        case .message(.alignment(let deg)):
            peerAzimuth = deg
        case .message(.debugAlign(let on)):
            debugAligned = on
        case .message(.sensor(let on)):
            useSensor(on, broadcast: false)
        case .message(.uwbToken(let data)):
            #if canImport(NearbyInteraction)
            (ranging as? UWBRanging)?.receive(token: data)
            #endif
        case .message(.status(let s)):
            remote = s
        }
    }

    private func applyPeerUWB(_ hasUWB: Bool) {
        peerUWBAvailable = hasUWB
        if !hasUWB && sensorRanging {
            useSensor(false, broadcast: false)
        }
    }

    private func begin(seed: UInt64, role r: Role) {
        let rules = Rulebook(seed: seed)
        role = r
        remote = Status()
        page = 0
        glitch.reset()
        statusClock = 0; glitchClock = 0; nextAlarmUptime = nil
        if r == .astronaut {
            let s = Ship(bomb: Bomb(rules: rules, seed: seed))
            s.onImportantChange = { [weak self, weak s] in
                guard let self, let s else { return }
                self.statusClock = 0
                self.link.send(.status(s.status(rate: self.rate)))
            }
            ship = s
            manual = nil
        } else {
            ship = nil
            manual = Manual(rules: rules)
        }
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

    /// Ambience follows the game: the galaxy-warp drive hum climbs with β on the ship;
    /// when low on time (< 60s), both phones trigger a warning beep every 5 real-world seconds.
    private func audio() {
        let status = ship?.status(rate: rate) ?? remote
        let playing = status.phase == .playing
        let beta = Tuning.beta(distance)
        Sound.shared.ambience(hum: ship != nil && playing ? 0.55 + 0.45 * beta : 0, pitch: 1 + 1.4 * beta * beta)
        if playing, status.remaining < 60, status.remaining > 0 {
            let now = ProcessInfo.processInfo.systemUptime
            if let next = nextAlarmUptime {
                if now >= next {
                    Sound.play(.alarm)
                    nextAlarmUptime = now + Tuning.lowTimeAlarmInterval
                }
            } else {
                Sound.play(.alarm)
                nextAlarmUptime = now + Tuning.lowTimeAlarmInterval
            }
        } else {
            nextAlarmUptime = nil
        }
    }

    private func tick() {
        let now = Date()
        let dt = min(now.timeIntervalSince(last), 0.1)
        last = now
        if let ship {
            ship.tick(dt, rate: rate)
            statusClock += dt
            if statusClock >= 0.2 { statusClock = 0; link.send(.status(ship.status(rate: rate))) }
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
