import SwiftUI
import UIKit

@main
struct UWBProximityApp: App {
    @StateObject private var manager = UWBManager()

    var body: some Scene {
        WindowGroup {
            ContentView(manager: manager)
                .preferredColorScheme(.dark)
                .onAppear {
                    // Keep screen awake so iOS does not suspend the UWB NISession
                    // while the iPhones sit on the desk next to your laptops.
                    UIApplication.shared.isIdleTimerDisabled = true
                }
        }
    }
}
