import Foundation
#if canImport(NearbyInteraction)
import NearbyInteraction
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
    /// New distance estimate in metres, on the main thread.
    var onDistance: ((Double) -> Void)? { get set }
    /// Short human-readable state for the range panel.
    var onStatus: ((String) -> Void)? { get set }
    func start()
    func stop()
}

/// Debug / fallback source: nothing is measured, the range-panel slider sets the distance.
final class SimulatedRanging: RangingProvider {
    var onDistance: ((Double) -> Void)?
    var onStatus: ((String) -> Void)?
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

    var onDistance: ((Double) -> Void)?
    var onStatus: ((String) -> Void)?
    /// Sends our archived discovery token to the partner phone.
    var sendToken: ((Data) -> Void)?

    private var session: NISession?
    private var peerToken: NIDiscoveryToken?
    private var smoothed: Double?
    private var running = false
    private static let smoothing = 0.35          // EMA weight of each new reading; UWB jitters a few cm

    func start() {
        guard Self.supported else { onStatus?("This iPhone has no UWB chip. Using the slider."); return }
        running = true
        smoothed = nil
        let s = NISession()                       // delegate callbacks arrive on the main queue
        s.delegate = self
        session = s
        if let token = s.discoveryToken,
           let data = try? NSKeyedArchiver.archivedData(withRootObject: token, requiringSecureCoding: true) {
            sendToken?(data)
        }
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
    }

    /// Partner's discovery token arrived over the game link.
    func receive(token data: Data) {
        guard let token = try? NSKeyedUnarchiver.unarchivedObject(ofClass: NIDiscoveryToken.self, from: data) else { return }
        peerToken = token
        guard running, let session else { return }      // kept for start() otherwise
        session.run(NINearbyPeerConfiguration(peerToken: token))
        onStatus?("UWB: locking on to partner…")
    }

    // MARK: NISessionDelegate

    func session(_ session: NISession, didUpdate nearbyObjects: [NINearbyObject]) {
        guard let peerToken, let obj = nearbyObjects.first(where: { $0.discoveryToken == peerToken }),
              let d = obj.distance else { return }
        let m = Double(d)
        let s = smoothed.map { $0 + Self.smoothing * (m - $0) } ?? m
        smoothed = s
        onDistance?(s)
        onStatus?(String(format: "UWB locked · %.2f m measured", m))
    }

    func session(_ session: NISession, didRemove nearbyObjects: [NINearbyObject], reason: NINearbyObject.RemovalReason) {
        switch reason {
        case .timeout:
            onStatus?("UWB: partner out of range, retrying…")
            if let peerToken { session.run(NINearbyPeerConfiguration(peerToken: peerToken)) }
        case .peerEnded:
            onStatus?("UWB: partner stopped ranging")
        @unknown default:
            break
        }
    }

    func sessionWasSuspended(_ session: NISession) {
        onStatus?("UWB paused: keep the app open on both phones")
    }

    func sessionSuspensionEnded(_ session: NISession) {
        if let peerToken { session.run(NINearbyPeerConfiguration(peerToken: peerToken)) }
    }

    func session(_ session: NISession, didInvalidateWith error: Error) {
        guard running, session === self.session else { return }
        if let e = error as? NIError, e.code == .userDidNotAllow {
            onStatus?("UWB blocked: allow Nearby Interactions in Settings › Celestial")
            running = false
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
