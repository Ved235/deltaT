import SwiftUI

/// Astronaut screen, landscape: the pilot's view of the flight deck. Drag to look around, tap a console
/// to open its puzzle in a modal window. The clock and range sit in a slim heads-up layer.
struct ShipView: View {
    @Environment(Mission.self) private var mission
    let ship: Ship
    @FocusState private var focused: Bool
    @State private var flash = false
    @State private var yaw = 0.0
    @State private var pitch = Cockpit.restPitch
    @State private var looked = false

    var body: some View {
        let beta = Tuning.beta(mission.distance)
        ZStack {
            CockpitView(ship: ship, beta: beta, yaw: $yaw, pitch: $pitch) { if !looked { withAnimation { looked = true } } }
                .ignoresSafeArea()
                .blur(radius: ship.open == nil ? 0 : 7)
                .overlay { Color.black.opacity(ship.open == nil ? 0 : 0.45).ignoresSafeArea().allowsHitTesting(false) }
            Theme.red.opacity(flash ? 0.3 : 0).ignoresSafeArea().allowsHitTesting(false)
            if ship.open == nil {
                HStack(alignment: .top) {
                    HUD(ship: ship, beta: beta)
                    Spacer(minLength: 0)
                    RangePanel(role: .astronaut, compact: true).frame(width: 220)
                }
                .padding(.top, 6)
                .frame(maxHeight: .infinity, alignment: .top)
                .transition(.opacity)
                if !looked {
                    Label("Drag to look around · tap a console", systemImage: "hand.draw")
                        .font(Theme.font(13, .semibold)).foregroundStyle(Theme.snow.opacity(0.8))
                        .padding(.horizontal, 12).padding(.vertical, 7)
                        .background(Capsule().fill(.black.opacity(0.55)).overlay(Capsule().strokeBorder(Theme.snow.opacity(0.15), lineWidth: Theme.line)))
                        .frame(maxHeight: .infinity, alignment: .center)
                        .offset(y: -40)
                        .allowsHitTesting(false)
                        .transition(.opacity)
                }
            }
            if let s = ship.open {
                ConsoleOverlay(station: s, ship: ship).transition(.scale(scale: 0.94).combined(with: .opacity))
            }
            if ship.phase != .playing { EndScreen(status: ship.status(gamma: mission.gamma)) }
        }
        .ignoresSafeArea(.keyboard)
        .animation(.snappy(duration: 0.25), value: ship.open)
        .animation(.easeInOut, value: ship.phase)
        .focusable()
        .focused($focused)
        .focusEffectDisabled()
        .onKeyPress(phases: .down) { press in            // hardware keyboard (simulator, BT keyboards)
            if ship.open != nil {
                if press.key == .escape { ship.open = nil; return .handled }
                return .ignored
            }
            let step = 10 * Double.pi / 180
            switch press.key {
            case .leftArrow: withAnimation(.snappy) { yaw = Cockpit.clampYaw(yaw - step) }; return .handled
            case .rightArrow: withAnimation(.snappy) { yaw = Cockpit.clampYaw(yaw + step) }; return .handled
            case .upArrow: withAnimation(.snappy) { pitch = Cockpit.clampPitch(pitch + step / 2) }; return .handled
            case .downArrow: withAnimation(.snappy) { pitch = Cockpit.clampPitch(pitch - step / 2) }; return .handled
            default: break
            }
            if let n = Int(press.characters), (1...Cockpit.stations.count).contains(n) {
                ship.use(Cockpit.stations[n - 1].station)
                return .handled
            }
            return .ignored
        }
        .onAppear { focused = true }
        .onChange(of: ship.open) { old, open in
            if open == nil { focused = true }
            if ship.phase == .playing { Sound.play(open == nil ? .close : .open) }
        }
        .onChange(of: ship.solved.count) { Sound.play(.seal) }
        .onChange(of: ship.phase) { _, p in if p != .playing { Sound.play(p == .won ? .win : .lose) } }
        .onChange(of: ship.strikes) {
            Sound.play(.strike)
            flash = true
            withAnimation(.easeOut(duration: 0.6)) { flash = false }
        }
        .sensoryFeedback(.error, trigger: ship.strikes)
        .sensoryFeedback(.success, trigger: ship.solved.count)
        .persistentSystemOverlays(.hidden)
    }
}

/// Heads-up readout: glowing charge clock, strikes, speed.
private struct HUD: View {
    let ship: Ship
    let beta: Double

    var body: some View {
        let low = ship.remaining < 60
        HStack(alignment: .center, spacing: 12) {
            VStack(alignment: .leading, spacing: 1) {
                Text("CHARGE CLOCK").caption(Theme.amber.opacity(0.7))
                GlowClock(text: clock(ship.remaining), tint: low ? Theme.red : Theme.amber, size: 28)
            }
            VStack(alignment: .leading, spacing: 5) {
                StrikeLights(strikes: ship.strikes, size: 18)
                HStack(spacing: 4) {
                    Text("v/c").font(Theme.font(10, .heavy)).foregroundStyle(Theme.pink.opacity(0.7))
                    GlowClock(text: String(format: "%.3f", beta), tint: Theme.pink, size: 12)
                }
            }
        }
        .padding(.horizontal, 12).padding(.vertical, 8)
        .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(.black.opacity(0.5))
            .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(Theme.snow.opacity(0.12), lineWidth: Theme.line)))
    }
}
