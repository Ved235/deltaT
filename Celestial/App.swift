import SwiftUI

@main
struct CelestialApp: App {
    #if canImport(UIKit)
    @UIApplicationDelegateAdaptor(AppDelegate.self) private var delegate
    #endif
    @State private var mission = Mission()
    var body: some Scene {
        WindowGroup {
            RootView().environment(mission).preferredColorScheme(.dark)
        }
    }
}

/// Each phone shows exactly one interface: lobby, astronaut deck or mission-control manual.
struct RootView: View {
    @Environment(Mission.self) private var mission

    var body: some View {
        ZStack(alignment: .top) {
            if let ship = mission.ship { ShipView(ship: ship) }
            else if let manual = mission.manual { ControlView(manual: manual) }
            else { LobbyView() }
            if mission.linkState == .lost {
                Button { mission.leave() } label: {
                    Label("PARTNER DISCONNECTED · TAP TO LEAVE", systemImage: "wifi.exclamationmark")
                        .font(Theme.font(13, .heavy)).foregroundStyle(Theme.snow).padding(.horizontal, 14).padding(.vertical, 9)
                        .background(Capsule().fill(Theme.red)).overlay(Capsule().strokeBorder(Theme.ink, lineWidth: Theme.line))
                }
                .padding(.top, 4)
            }
        }
        .background(Theme.bg)
        #if canImport(UIKit)
        .onChange(of: mission.role, initial: true) { _, r in Orientation.lock(r == .astronaut ? .landscape : .portrait) }
        #endif
    }
}

private struct LobbyView: View {
    @Environment(Mission.self) private var mission
    @State private var role = Role.astronaut
    @State private var code = ""

    var body: some View {
        ZStack {
            SpaceBackdrop()
                .overlay(alignment: .bottomTrailing) {      // Kenney planet (CC0); overlay so it never sizes the layout
                    ShadedPlanet(name: "DRAX", light: UnitPoint(x: 0.15, y: 0.1)).frame(width: 520, height: 520).offset(x: 190, y: 250)
                }
                .overlay(alignment: .topLeading) {
                    ShadedPlanet(name: "ELYSIA").frame(width: 90, height: 90).offset(x: 22, y: 70)
                }
                .clipped()
                .ignoresSafeArea()
                .allowsHitTesting(false)
            VStack(spacing: 16) {
                Spacer(minLength: 0)
                HStack(alignment: .center, spacing: 10) {
                    ShipBadge(flame: 0.5).frame(width: 52, height: 78).rotationEffect(.degrees(12))
                    VStack(alignment: .leading, spacing: 2) {
                        Text("CELESTIAL").font(Theme.display(34)).kerning(2)
                            .foregroundStyle(LinearGradient(colors: [Color(hex: 0xFFF1D0), Theme.amber, Theme.orange.mixed(.black, 0.2)], startPoint: .top, endPoint: .bottom))
                            .inked(0.8, drop: 3).glow(Theme.amber, 6)
                        Text("OUT OF SYNC").font(Theme.font(15, .heavy)).kerning(6).foregroundStyle(Theme.snow.opacity(0.85)).inked(0.6, drop: 2)
                    }
                }
                Text("Two phones. One bomb. Time bends with distance.")
                    .font(Theme.font(14, .bold)).foregroundStyle(Theme.snow.opacity(0.75))
                Spacer(minLength: 0)
                switch mission.linkState {
                case .hosting(let c): waiting(title: "ROOM CODE", code: c, note: "Your partner taps JOIN and types this code.")
                case .joining(let c): waiting(title: "SEARCHING FOR", code: c, note: "Keep both phones close, with Wi-Fi and Bluetooth on.")
                default: menu
                }
                Spacer(minLength: 0)
            }
            .padding(20)
        }
        .overlay(alignment: .topTrailing) { SoundToggle().padding(.trailing, 16).padding(.top, 4) }
        .foregroundStyle(Theme.snow)
    }

    private var menu: some View {
        VStack(spacing: 14) {
            VStack(spacing: 12) {
                Text("PICK YOUR ROLE").caption()
                HStack(spacing: 10) {
                    roleCard(.astronaut, "ASTRONAUT", "Fly the ship, defuse the charge") { HelmetBadge().frame(width: 62, height: 62) }
                    roleCard(.control, "MISSION CONTROL", "Read the manual, guide the crew") {
                        Image(systemName: "book.pages.fill").font(.system(size: 34, weight: .regular))
                            .foregroundStyle(LinearGradient(colors: [Theme.paper, Theme.paper2.mixed(.black, 0.3)], startPoint: .top, endPoint: .bottom))
                            .inked(0.6, drop: 3).frame(height: 62)
                    }
                }
                Button("CREATE ROOM") { mission.host(as: role) }.buttonStyle(KeyButton(size: 18))
            }
            .chunk()
            VStack(spacing: 12) {
                Text("OR JOIN A ROOM").caption()
                HStack(spacing: 10) {
                    TextField("", text: $code, prompt: Text("CODE").foregroundStyle(Theme.amber.opacity(0.25)))
                        .font(Theme.mono(24)).kerning(6).multilineTextAlignment(.center).foregroundStyle(Theme.amber.mixed(.white, 0.4)).tint(Theme.amber).codeField()
                        .onChange(of: code) { code = String(code.uppercased().filter(\.isLetter).prefix(4)) }
                        .padding(.vertical, 8)
                        .background(ScreenGlass(radius: 10, tint: Theme.amber))
                    Button("JOIN") { mission.join(code: code) }.buttonStyle(KeyButton(tint: Theme.cyan, size: 18)).frame(width: 110)
                        .disabled(code.count != 4)
                }
            }
            .chunk()
        }
    }

    private func roleCard(_ r: Role, _ title: String, _ note: String, @ViewBuilder art: () -> some View) -> some View {
        let on = role == r
        return Button { role = r; Sound.play(.toggle) } label: {
            VStack(spacing: 6) {
                art()
                Text(title).font(Theme.display(11)).foregroundStyle(on ? Theme.amber.mixed(.white, 0.4) : Theme.snow.opacity(0.8)).lineLimit(1).minimumScaleFactor(0.7)
                Text(note).font(Theme.font(12, .medium)).foregroundStyle(Theme.snow.opacity(on ? 0.75 : 0.5))
                    .multilineTextAlignment(.center).fixedSize(horizontal: false, vertical: true)
            }
            .frame(maxWidth: .infinity, minHeight: 132)
            .padding(.horizontal, 6)
            .background(Slab(fill: on ? Theme.panelHi : Theme.panel, radius: 14, drop: on ? 6 : 2))
            .overlay {
                RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(Theme.amber.opacity(on ? 0.9 : 0), lineWidth: 1.2)
                    .shadow(color: Theme.amber.opacity(on ? 0.7 : 0), radius: 6)
            }
        }
        .buttonStyle(.plain)
        .animation(.snappy(duration: 0.12), value: on)
    }

    private func waiting(title: String, code: String, note: String) -> some View {
        VStack(spacing: 14) {
            Text(title).caption()
            HStack(spacing: 8) {
                ForEach(Array(code.enumerated()), id: \.offset) { _, ch in
                    GlowClock(text: String(ch), tint: Theme.amber, size: 38)
                        .frame(width: 54, height: 64)
                        .background(ScreenGlass(radius: 10, tint: Theme.amber))
                }
            }
            ProgressView().tint(Theme.amber).controlSize(.large)
            Text(note).font(Theme.font(13, .semibold)).foregroundStyle(Theme.snow.opacity(0.7)).multilineTextAlignment(.center)
            Button("CANCEL") { mission.leave() }.buttonStyle(KeyButton(tint: Theme.metal))
        }
        .chunk(padding: 20)
    }
}

/// Speaker key in the lobby; the choice is remembered.
private struct SoundToggle: View {
    @State private var muted = Sound.shared.muted
    var body: some View {
        Button {
            muted.toggle()
            Sound.shared.muted = muted
            if !muted { Sound.play(.toggle) }
        } label: {
            IconChip(symbol: muted ? "speaker.slash.fill" : "speaker.wave.2.fill", fill: Theme.panelHi,
                     tint: muted ? Theme.snow.opacity(0.5) : Theme.amber, size: 34)
        }
        .accessibilityLabel(muted ? "Sound off" : "Sound on")
    }
}
