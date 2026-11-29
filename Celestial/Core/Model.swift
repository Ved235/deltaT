import SwiftUI

enum Role: String, Codable {
    case astronaut, control
    var other: Role { self == .astronaut ? .control : .astronaut }
}

/// The five locks on the singularity charge, one per room.
enum Module: String, Codable, CaseIterable, Identifiable {
    case comms, electrical, reactor, shields, navigation
    var id: String { rawValue }
    var room: String { rawValue.uppercased() }
    var icon: String {
        switch self {
        case .comms: "antenna.radiowaves.left.and.right"
        case .electrical: "bolt.horizontal.fill"
        case .reactor: "atom"
        case .shields: "hexagon.fill"
        case .navigation: "scope"
        }
    }
    var title: String {
        switch self {
        case .comms: "STELLAR MORSE"
        case .electrical: "WIRING BUS"
        case .reactor: "MANIFOLD SEALS"
        case .shields: "HEX PRIMING"
        case .navigation: "STAR CHART"
        }
    }
}

enum MissionPhase: String, Codable { case playing, won, timeout, overload }

/// Astronaut → Mission Control telemetry. Carries no puzzle content.
struct Status: Codable, Equatable {
    var remaining = Tuning.shipTime
    var rate = 1.0                // ship-clock seconds per real second
    var earth = 0.0
    var strikes = 0
    var solved: Set<Module> = []
    var phase = MissionPhase.playing
}

enum Message: Codable {
    case start(seed: UInt64, senderRole: Role, senderHasUWB: Bool)
    case capabilities(hasUWB: Bool)
    case distance(Double)
    case alignment(Double?)      // horizontal azimuth in degrees; nil = no clear line of sight
    case debugAlign(Bool)        // debug alignment toggle when UWB sensor is off
    case status(Status)
    case sensor(Bool)            // UWB on/off, mirrored on both phones
    case uwbToken(Data)          // archived NIDiscoveryToken
}

/// All gameplay tuning in one place. Distances in metres.
enum Tuning {
    static let shipTime: Double = 300       // bomb clock, in ship seconds
    static let maxStrikes = 3
    static let rangeSpan = 0.0...8.0        // slider span; UWB readings are clamped to it
    static let veryCloseRange = 0.6         // below: the charge clock races
    static let closeRange = 1.5             // below: clock runs slightly fast; crystal-clear manual
    static let farRange = 5.0               // above: clock slows (dilation), manual decays hardest
    static let fullRange = 8.0              // effects saturate here
    static let maxBeta = 0.943              // v/c at full range (drives the star streaks and drive hum)
    // Ship-clock seconds per real second in each band. Huddling together is punished hard;
    // only the medium band is neutral, and distance buys time at the cost of a glitching manual.
    static let veryCloseRate = 3.0
    static let closeRate = 1.5
    static let farMinRate = 0.5             // at full range
    static let maxGlitch = 0.55             // share of manual tokens glitched at full range
    static let glitchLife = 1.0...2.0       // seconds a token stays scrambled
    static let glitchRate = 0.18            // seconds between re-scrambles of glitched tokens
    static let lowTimeAlarmInterval = 5.0   // real-world seconds between low-time warning beeps
    static let alignmentLimitDegrees = 45.0 // generous ±45° horizontal cone for Comms transmit

    enum Tier { case veryClose, close, medium, far }

    static func level(_ d: Double) -> Double { min(max((d - closeRange) / (fullRange - closeRange), 0), 1) }
    static func beta(_ d: Double) -> Double { maxBeta * level(d).squareRoot() }
    /// Ship-clock seconds per real second at distance `d`.
    static func clockRate(_ d: Double) -> Double {
        switch tier(d) {
        case .veryClose: veryCloseRate
        case .close: closeRate
        case .medium: 1
        case .far: 1 - (1 - farMinRate) * min(max((d - farRange) / (fullRange - farRange), 0), 1)
        }
    }
    static func glitch(_ d: Double) -> Double { maxGlitch * level(d) }
    static func tier(_ d: Double) -> Tier { d < veryCloseRange ? .veryClose : d < closeRange ? .close : d < farRange ? .medium : .far }
}

/// Deterministic RNG so both phones derive the same rulebook from one seed.
struct SeededRNG: RandomNumberGenerator {
    var state: UInt64
    mutating func next() -> UInt64 {
        state &+= 0x9E37_79B9_7F4A_7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
        z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
        return z ^ (z >> 31)
    }
}

func clock(_ t: Double) -> String {
    let t = max(0, t)
    return String(format: "%02d:%04.1f", Int(t) / 60, t.truncatingRemainder(dividingBy: 60))
}

extension Array {
    subscript(safe i: Int) -> Element? { indices.contains(i) ? self[i] : nil }
}
