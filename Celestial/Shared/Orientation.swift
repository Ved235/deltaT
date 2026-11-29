#if canImport(UIKit)
import UIKit

/// Per-screen orientation lock: the astronaut deck is landscape, lobby and manual stay portrait.
final class AppDelegate: NSObject, UIApplicationDelegate {
    static var mask: UIInterfaceOrientationMask = .portrait

    func application(_ application: UIApplication, supportedInterfaceOrientationsFor window: UIWindow?) -> UIInterfaceOrientationMask {
        Self.mask
    }
}

enum Orientation {
    @MainActor static func lock(_ mask: UIInterfaceOrientationMask) {
        guard AppDelegate.mask != mask else { return }
        AppDelegate.mask = mask
        for case let scene as UIWindowScene in UIApplication.shared.connectedScenes {
            for window in scene.windows { window.rootViewController?.setNeedsUpdateOfSupportedInterfaceOrientations() }
            scene.requestGeometryUpdate(.iOS(interfaceOrientations: mask)) { _ in }
        }
    }
}
#endif
