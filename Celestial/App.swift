import SwiftUI
#if canImport(UIKit)
import UIKit
#endif

@main
struct CelestialApp: App {
    #if canImport(UIKit)
    @UIApplicationDelegateAdaptor(AppDelegate.self) private var delegate
    #endif
    @State private var mission = Mission()
    var body: some Scene {
        WindowGroup {
            RootView()
                .environment(mission)
                .preferredColorScheme(.dark)
                .onAppear { Sound.shared.prewarm() }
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
                        .font(Theme.font(13, .black)).foregroundStyle(Theme.snow).padding(.horizontal, 14).padding(.vertical, 9)
                        .background(Capsule().fill(Theme.red)).overlay(Capsule().strokeBorder(Theme.ink, lineWidth: 3))
                }
                .padding(.top, 4)
            }
        }
        .background(Theme.bg)
        #if canImport(UIKit)
        .onChange(of: mission.role, initial: true) { _, r in
            // Dismiss any active keyboard responder BEFORE rotating window geometry so UIKit
            // never gets stuck in a broken landscape/portrait keyboard state!
            UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil)
            Orientation.lock(r == .astronaut ? .landscape : .portrait)
        }
        #endif
    }
}

private struct LobbyView: View {
    @Environment(Mission.self) private var mission
    @State private var role = Role.astronaut
    @State private var code = ""
    @State private var muted = Sound.shared.muted
    @FocusState private var codeFocused: Bool

    var body: some View {
        GeometryReader { geo in
            ZStack {
                SpaceBackdrop()
                    .overlay(alignment: .bottomTrailing) {
                        Sprite.planet("DRAX").resizable().scaledToFit().frame(width: 520, height: 520).offset(x: 190, y: 250)
                    }
                    .overlay(alignment: .topLeading) {
                        Sprite.planet("ELYSIA").resizable().scaledToFit().frame(width: 90, height: 90).offset(x: 22, y: 70)
                    }
                    .clipped()
                    .ignoresSafeArea()
                    .allowsHitTesting(false)

                ScrollView {
                    VStack(spacing: 16) {
                        HStack {
                            Spacer()
                            Button {
                                muted.toggle()
                                Sound.shared.muted = muted
                                if !muted { Sound.play(.toggle) }
                            } label: {
                                IconChip(symbol: muted ? "speaker.slash.fill" : "speaker.wave.2.fill",
                                         fill: muted ? Theme.panelHi : Theme.amber,
                                         tint: muted ? Theme.snow.opacity(0.7) : Theme.ink,
                                         size: 38)
                            }
                            .accessibilityLabel(muted ? "Unmute sound" : "Mute sound")
                        }
                        Spacer(minLength: 8)
                        HStack(alignment: .center, spacing: 10) {
                            ShipBadge(flame: 0.5).frame(width: 52, height: 78).rotationEffect(.degrees(12))
                            VStack(alignment: .leading, spacing: 2) {
                                (Text("DELTA ").font(Theme.display(44)) + Text("t").font(Theme.font(56, .black).italic()))
                                    .foregroundStyle(Theme.amber).inked(3, drop: 5)
                                    .accessibilityLabel("Delta t")
                            }
                        }

                        Spacer(minLength: 8)
                        switch mission.linkState {
                        case .hosting(let c): waiting(title: "ROOM CODE", code: c, note: "Your partner taps JOIN and types this code.")
                        case .joining(let c): waiting(title: "SEARCHING FOR", code: c, note: "Keep both phones close, with Bluetooth on.")
                        default: menu
                        }
                        Spacer(minLength: 8)
                    }
                    .padding(20)
                    .frame(minHeight: geo.size.height)
                }
                .scrollIndicators(.hidden)
                .scrollDismissesKeyboard(.interactively)
            }
        }
        .foregroundStyle(Theme.snow)
    }

    private var menu: some View {
        VStack(spacing: 14) {
            VStack(spacing: 12) {
                Text("PICK YOUR ROLE").caption()
                HStack(spacing: 10) {
                    roleCard(.astronaut, "ASTRONAUT", "") { AstronautBadge().frame(width: 44, height: 62) }
                    roleCard(.control, "MISSION CONTROL", "") {
                        Image(systemName: "book.pages.fill").font(.system(size: 34, weight: .black)).foregroundStyle(Theme.amber)
                            .inked(2, drop: 3).frame(height: 62)
                    }
                }
                Button("CREATE ROOM") {
                    codeFocused = false
                    mission.host(as: role)
                }
                .buttonStyle(ChunkyButton(size: 18))
            }
            .chunk()
            VStack(spacing: 12) {
                Text("OR JOIN A ROOM").caption()
                HStack(spacing: 10) {
                    TextField("", text: $code, prompt: Text("CODE").foregroundStyle(Theme.ink.opacity(0.3)))
                        .font(Theme.font(26, .black).monospaced())
                        .multilineTextAlignment(.center)
                        .foregroundStyle(Theme.ink)
                        .codeField()
                        .focused($codeFocused)
                        .submitLabel(.join)
                        .onSubmit {
                            if code.count == 4 {
                                codeFocused = false
                                mission.join(code: code)
                            }
                        }
                        .onChange(of: code) { _, newValue in
                            let clean = String(newValue.uppercased().filter { $0.isASCII && $0.isLetter }.prefix(4))
                            if clean != code { code = clean }
                        }
                        .padding(.vertical, 8)
                        .padding(.horizontal, 6)
                        .frame(maxWidth: .infinity)
                        .background(RoundedRectangle(cornerRadius: 12).fill(Theme.paper).overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(Theme.ink, lineWidth: 3)))
                        .contentShape(Rectangle())
                        .onTapGesture { codeFocused = true }

                    Button("JOIN") {
                        codeFocused = false
                        mission.join(code: code)
                    }
                    .buttonStyle(ChunkyButton(tint: Theme.cyan, size: 18))
                    .frame(width: 110)
                    .disabled(code.count != 4)
                }
            }
            .chunk()
        }
    }

    private func roleCard(_ r: Role, _ title: String, _ note: String, @ViewBuilder art: () -> some View) -> some View {
        let on = role == r
        return Button {
            codeFocused = false
            role = r
            Sound.play(.toggle)
        } label: {
            VStack(spacing: 6) {
                art()
                Text(title).font(Theme.display(12)).foregroundStyle(on ? Theme.ink : Theme.snow).lineLimit(1).minimumScaleFactor(0.7)
                Text(note).font(Theme.font(11, .semibold)).foregroundStyle(on ? Theme.ink.opacity(0.7) : Theme.snow.opacity(0.55))
                    .multilineTextAlignment(.center).fixedSize(horizontal: false, vertical: true)
            }
            .frame(maxWidth: .infinity, minHeight: 132)
            .padding(.horizontal, 6)
            .background(Slab(fill: on ? Theme.amber : Theme.panelHi, radius: 16, line: 3, drop: on ? 2 : 5))
            .offset(y: on ? 3 : 0)
            .padding(.bottom, 5)
        }
        .buttonStyle(.plain)
        .animation(.snappy(duration: 0.12), value: on)
    }

    private func waiting(title: String, code: String, note: String) -> some View {
        VStack(spacing: 14) {
            Text(title).caption()
            HStack(spacing: 8) {
                ForEach(Array(code.enumerated()), id: \.offset) { _, ch in
                    Text(String(ch)).font(Theme.font(38, .black)).foregroundStyle(Theme.ink)
                        .frame(width: 54, height: 64)
                        .background(Slab(fill: Theme.amber, radius: 12, line: 3, drop: 5))
                }
            }
            .padding(.bottom, 5)
            ProgressView().tint(Theme.amber).controlSize(.large)
            Text(note).font(Theme.font(13, .semibold)).foregroundStyle(Theme.snow.opacity(0.7)).multilineTextAlignment(.center)
            Button("CANCEL") { mission.leave() }.buttonStyle(ChunkyButton(tint: Theme.metal))
        }
        .chunk(padding: 20)
    }
}
