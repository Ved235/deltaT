import Foundation
#if canImport(NearbyInteraction)
import NearbyInteraction
#endif
#if canImport(UIKit)
import UIKit
#endif

enum RangingConfig {
    /// DEBUG SWITCH.
    /// `true`: measure the phone-to-phone distance with Ultra-Wideband (iPhone 11 or later, U1/U2 chip).
    /// `false`: skip UWB entirely and drive the distance from the range-panel slider (the old placeholder),
    ///   e.g. when testing puzzles at a desk or in the simulator.
    /// Devices without UWB (and the simulator) fall back to the slider automatically either way.
    static let useUWB = true
}

/// Source of phone-to-phone distance.
protocol RangingProvider: AnyObject {
    var isRunning: Bool { get }
    /// New distance estimate in metres, on the main thread.
    var onDistance: ((Double) -> Void)? { get set }
    /// Horizontal angle to partner in degrees (0 = dead ahead, nil = no clear line of sight).
    var onDirection: ((Double?) -> Void)? { get set }
    /// Short human-readable state for the range panel.
    var onStatus: ((String) -> Void)? { get set }
    /// Fired if UWB becomes permanently unavailable at runtime (e.g. permission denied).
    var onUnavailable: (() -> Void)? { get set }
    func start()
    func stop()
}

/// Debug / fallback source: nothing is measured, the range-panel slider sets the distance.
final class SimulatedRanging: RangingProvider {
    let isRunning = false
    var onDistance: ((Double) -> Void)?
    var onDirection: ((Double?) -> Void)?
    var onStatus: ((String) -> Void)?
    var onUnavailable: (() -> Void)?
    func start() {}
    func stop() {}
}

#if canImport(NearbyInteraction)
/// Ultra-Wideband ranging with NearbyInteraction, ported from the team's UWBProximity prototype.
/// Discovery tokens travel over the game's existing MultipeerConnectivity link (`Message.uwbToken`),
/// so the two phones that are already paired range each other, with no second Bluetooth pairing.
/// Both phones measure; each one applies its own reading locally.
final class UWBRanging: NSObject, RangingProvider, NISessionDelegate {
    static var supported: Bool { NISession.deviceCapabilities.supportsPreciseDistanceMeasurement }

    var isRunning: Bool { running }
    var onDistance: ((Double) -> Void)?
    var onDirection: ((Double?) -> Void)?
    var onStatus: ((String) -> Void)?
    var onUnavailable: (() -> Void)?
    /// Sends our archived discovery token to the partner phone.
    var sendToken: ((Data) -> Void)?

    private var session: NISession?
    private var peerToken: NIDiscoveryToken?
    private var smoothed: Double?
    private var smoothedAzimuth: Double?
    private var lastReportedDistance: Double?
    private var lastReportedAzimuth: Double?
    private var lastAzimuthSentUptime: TimeInterval = 0
    private var lastValidDirectionUptime: TimeInterval = 0
    private var hadLineOfSight = false
    private var lastStatusBucket: Int?
    private var running = false
    private static let smoothing = 0.35          // EMA weight of each new reading; UWB jitters a few cm
    private static let angleSmoothing = 0.35
    private static let directionHoldSeconds = 3.0 // hold lock across brief vertical-tilt UWB cone dropouts

    func start() {
        guard Self.supported else {
            onStatus?("This iPhone has no UWB chip. Using the slider.")
            onUnavailable?()
            return
        }
        running = true
        smoothed = nil
        smoothedAzimuth = nil
        lastReportedDistance = nil
        lastReportedAzimuth = nil
        hadLineOfSight = false
        lastStatusBucket = nil
        session?.invalidate()
        let s = NISession()                       // delegate callbacks arrive on the main queue
        s.delegate = self
        session = s
        sendLocalToken()
        if let peerToken {
            s.run(NINearbyPeerConfiguration(peerToken: peerToken))
            onStatus?("UWB: locking on to partner…")
        } else {
            onStatus?("UWB: waiting for the partner phone…")
        }
    }

    func stop() {
        running = false
        session?.invalidate()
        session = nil
        peerToken = nil
        clearDirection()
        smoothed = nil
        lastReportedDistance = nil
        lastStatusBucket = nil
    }

    private func clearDirection() {
        smoothedAzimuth = nil
        lastReportedAzimuth = nil
        if hadLineOfSight {
            hadLineOfSight = false
            onDirection?(nil)
        }
    }

    private func sendLocalToken() {
        guard let token = session?.discoveryToken,
              let data = try? NSKeyedArchiver.archivedData(withRootObject: token, requiringSecureCoding: true) else { return }
        sendToken?(data)
    }

    /// Partner's discovery token arrived over the game link.
    func receive(token data: Data) {
        guard let token = try? NSKeyedUnarchiver.unarchivedObject(ofClass: NIDiscoveryToken.self, from: data) else { return }
        let isNewPeerToken = (peerToken != token)
        peerToken = token
        guard running, let session else { return }      // kept for start() otherwise
        if isNewPeerToken { sendLocalToken() }          // ensure partner also has our active token after restarts
        lastStatusBucket = nil
        session.run(NINearbyPeerConfiguration(peerToken: token))
        onStatus?("UWB: locking on to partner…")
    }

    // MARK: NISessionDelegate

    func session(_ session: NISession, didUpdate nearbyObjects: [NINearbyObject]) {
        guard let peerToken, let obj = nearbyObjects.first(where: { $0.discoveryToken == peerToken }) else { return }

        // Horizontal alignment (adapts to Portrait vs Landscape, falls back to `horizontalAngle` when
        // vertical tilt clips the narrow 3D AoA cone, and holds lock for 3s across brief tilt dropouts).
        let now = ProcessInfo.processInfo.systemUptime
        var measuredDeg: Double? = nil

        if let dir = obj.direction {
            #if canImport(UIKit)
            let orientation = (UIApplication.shared.connectedScenes.first as? UIWindowScene)?.interfaceOrientation ?? .portrait
            let horiz: Float = switch orientation {
            case .landscapeLeft: dir.y
            case .landscapeRight: -dir.y
            case .portraitUpsideDown: -dir.x
            default: dir.x
            }
            #else
            let horiz = dir.x
            #endif
            // Project onto the horizontal plane (`atan2` with forward -z) so vertical tilt doesn't skew azimuth
            let forward = max(Double(-dir.z), 0.15)
            measuredDeg = atan2(Double(horiz), forward) * 180.0 / .pi
        } else if let hRad = obj.horizontalAngle {
            // Fallback when vertical tilt exits the 3D elevation cone but UWB still tracks horizontal bearing
            measuredDeg = Double(hRad) * 180.0 / .pi
        }

        if let deg = measuredDeg {
            lastValidDirectionUptime = now
            let az = smoothedAzimuth.map { $0 + Self.angleSmoothing * (deg - $0) } ?? deg
            smoothedAzimuth = az
            let prevAligned = lastReportedAzimuth.map { abs($0) <= Tuning.alignmentLimitDegrees } ?? false
            let nowAligned = abs(az) <= Tuning.alignmentLimitDegrees
            if !hadLineOfSight || prevAligned != nowAligned || (now - lastAzimuthSentUptime >= 0.08 && abs(az - (lastReportedAzimuth ?? 999)) >= 1.5) {
                hadLineOfSight = true
                lastReportedAzimuth = az
                lastAzimuthSentUptime = now
                onDirection?(az)
            }
        } else if hadLineOfSight, now - lastValidDirectionUptime > Self.directionHoldSeconds {
            clearDirection()
        }

        guard let d = obj.distance else { return }
        let m = Double(d)
        let s = smoothed.map { $0 + Self.smoothing * (m - $0) } ?? m
        smoothed = s
        if lastReportedDistance == nil || abs(s - lastReportedDistance!) >= 0.015 {
            lastReportedDistance = s
            onDistance?(s)
        }
        let bucket = Int((m * 20).rounded())            // update status label every 5 cm instead of 60 Hz
        if bucket != lastStatusBucket {
            lastStatusBucket = bucket
            onStatus?(String(format: "UWB locked · %.2f m measured", m))
        }
    }

    func session(_ session: NISession, didRemove nearbyObjects: [NINearbyObject], reason: NINearbyObject.RemovalReason) {
        lastStatusBucket = nil
        clearDirection()
        switch reason {
        case .timeout:
            onStatus?("UWB: partner out of range, retrying…")
            if let peerToken { session.run(NINearbyPeerConfiguration(peerToken: peerToken)) }
        case .peerEnded:
            peerToken = nil                             // invalidated peer tokens cannot be reused
            onStatus?("UWB: partner reset ranging, waiting…")
        @unknown default:
            break
        }
    }

    func sessionWasSuspended(_ session: NISession) {
        lastStatusBucket = nil
        clearDirection()
        onStatus?("UWB paused: keep the app open on both phones")
    }

    func sessionSuspensionEnded(_ session: NISession) {
        if let peerToken { session.run(NINearbyPeerConfiguration(peerToken: peerToken)) }
    }

    func session(_ session: NISession, didInvalidateWith error: Error) {
        guard running, session === self.session else { return }
        lastStatusBucket = nil
        clearDirection()
        if let e = error as? NIError, e.code == .userDidNotAllow {
            onStatus?("UWB blocked: allow Nearby Interactions in Settings › Delta t")
            running = false
            onUnavailable?()
            return
        }
        onStatus?("UWB: restarting session…")
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { [weak self] in
            guard let self, self.running else { return }
            self.start()                         // fresh session + new token for the partner; keeps peerToken
        }
    }
}
#endif
