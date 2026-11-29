import SwiftUI

/// Device tilt (−1…1) used for parallax on the Mission Control hologram.
@Observable final class Tilt {
    private(set) var roll = 0.0
    private(set) var pitch = 0.0
    @ObservationIgnored private let source = MotionSource()

    func start() {
        source.start { [weak self] r, p in
            self?.roll = max(-1, min(1, r))
            self?.pitch = max(-1, min(1, p))
        }
    }
    func stop() { source.stop() }
}

#if os(iOS)
import CoreMotion

private final class MotionSource {
    private let manager = CMMotionManager()
    func start(_ update: @escaping (Double, Double) -> Void) {
        guard manager.isDeviceMotionAvailable else { return }
        manager.deviceMotionUpdateInterval = 1 / 30
        manager.startDeviceMotionUpdates(to: .main) { m, _ in
            guard let a = m?.attitude else { return }
            update(a.roll, a.pitch - 0.7)   // ~40° is the natural holding angle
        }
    }
    func stop() { manager.stopDeviceMotionUpdates() }
}
#else
private final class MotionSource {
    func start(_ update: @escaping (Double, Double) -> Void) {}
    func stop() {}
}
#endif
