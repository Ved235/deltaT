import SwiftUI

struct ContentView: View {
    @ObservedObject var manager: UWBManager
    @State private var pulsePhase: Bool = false
    @State private var showLaptopSync: Bool = false

    private var themeColor: Color {
        switch manager.currentZone {
        case .veryClose: return Color(red: 0.06, green: 0.73, blue: 0.51) // Emerald
        case .close:     return Color(red: 0.22, green: 0.74, blue: 0.97) // Cyan
        case .medium:    return Color(red: 0.96, green: 0.62, blue: 0.04) // Amber
        case .far:       return Color(red: 0.98, green: 0.45, blue: 0.09) // Orange
        case .searching: return Color.gray
        }
    }

    var body: some View {
        ScrollView {
            VStack(spacing: 20) {
                headerSection
                radarCard
                binaryVerdictCard
                controlsCard
                laptopSyncCard
            }
            .padding(.horizontal, 18)
            .padding(.vertical, 14)
        }
        .background(
            LinearGradient(
                colors: [Color(red: 0.05, green: 0.09, blue: 0.16), Color(red: 0.03, green: 0.05, blue: 0.09)],
                startPoint: .top,
                endPoint: .bottom
            )
            .ignoresSafeArea()
        )
        .onAppear {
            withAnimation(.easeInOut(duration: 1.4).repeatForever(autoreverses: true)) {
                pulsePhase = true
            }
        }
    }

    // MARK: - Header
    private var headerSection: some View {
        HStack {
            VStack(alignment: .leading, spacing: 3) {
                Text("UWB Proximity")
                    .font(.system(size: 22, weight: .bold, design: .rounded))
                    .foregroundColor(.white)
                Text("This iPhone: \(manager.localPeerName)")
                    .font(.caption)
                    .foregroundColor(.gray)
            }
            Spacer()
            Button {
                manager.startDiscoveryAndSession()
            } label: {
                Label("Reset", systemImage: "arrow.clockwise")
                    .font(.caption.weight(.semibold))
                    .padding(.horizontal, 12)
                    .padding(.vertical, 7)
                    .background(Color.white.opacity(0.1))
                    .clipShape(Capsule())
                    .foregroundColor(.white)
            }
        }
    }

    // MARK: - Main UWB Radar & Distance Ring
    private var radarCard: some View {
        VStack(spacing: 14) {
            // Connection pill
            HStack(spacing: 7) {
                Circle()
                    .fill(manager.connectedPeerName != nil ? Color.green : Color.orange)
                    .frame(width: 8, height: 8)
                Text(manager.statusMessage)
                    .font(.caption.weight(.medium))
                    .foregroundColor(.white.opacity(0.88))
                    .lineLimit(1)
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 6)
            .background(Color.white.opacity(0.07))
            .clipShape(Capsule())

            ZStack {
                // Outer animated pulse ring
                Circle()
                    .stroke(themeColor.opacity(0.22), lineWidth: 2)
                    .frame(width: 240, height: 240)
                    .scaleEffect(pulsePhase ? 1.06 : 0.94)

                Circle()
                    .stroke(themeColor.opacity(0.45), lineWidth: 3)
                    .frame(width: 195, height: 195)

                Circle()
                    .fill(Color.black.opacity(0.45))
                    .frame(width: 185, height: 185)

                VStack(spacing: 4) {
                    Text(manager.currentZone.rawValue)
                        .font(.system(size: 14, weight: .heavy, design: .rounded))
                        .tracking(1.4)
                        .foregroundColor(themeColor)

                    if let d = manager.distanceMeters {
                        Text(String(format: "%.2f m", d))
                            .font(.system(size: 42, weight: .black, design: .rounded))
                            .monospacedDigit()
                            .foregroundColor(.white)

                        Text("\(Int((d * 100).rounded())) cm")
                            .font(.system(size: 15, weight: .semibold, design: .rounded))
                            .monospacedDigit()
                            .foregroundColor(.gray)
                    } else {
                        Text("-- m")
                            .font(.system(size: 40, weight: .bold, design: .rounded))
                            .foregroundColor(.gray.opacity(0.6))
                        Text("Open app on 2nd iPhone")
                            .font(.caption2)
                            .foregroundColor(.gray)
                    }
                }
            }
            .padding(.vertical, 6)

            // Direction Arrow (when inside UWB Angle-of-Arrival cone)
            HStack(spacing: 10) {
                if let az = manager.azimuthRadians {
                    Image(systemName: "location.north.fill")
                        .font(.system(size: 20, weight: .bold))
                        .foregroundColor(themeColor)
                        .rotationEffect(.radians(Double(az)))
                        .animation(.easeOut(duration: 0.15), value: az)

                    let deg = Int((az * 180 / .pi).rounded())
                    Text("Direction: \(deg > 0 ? "+\(deg)" : "\(deg)")°")
                        .font(.footnote.weight(.semibold))
                        .monospacedDigit()
                        .foregroundColor(.white)
                } else if manager.distanceMeters != nil {
                    Image(systemName: "antenna.radiowaves.left.and.right")
                        .foregroundColor(themeColor)
                    Text("Omnidirectional UWB ToF active (point top of phone for arrow)")
                        .font(.caption2)
                        .foregroundColor(.gray)
                } else {
                    Text("Place each iPhone next to a laptop to measure exact separation")
                        .font(.caption2)
                        .foregroundColor(.gray)
                }
            }
        }
        .padding(18)
        .frame(maxWidth: .infinity)
        .background(Color.white.opacity(0.05))
        .overlay(
            RoundedRectangle(cornerRadius: 20)
                .stroke(themeColor.opacity(0.35), lineWidth: 1)
        )
        .cornerRadius(20)
    }

    // MARK: - Clear Binary CLOSE vs FAR Verdict Banner
    private var binaryVerdictCard: some View {
        HStack {
            VStack(alignment: .leading, spacing: 3) {
                Text("LAPTOP PROXIMITY VERDICT")
                    .font(.caption2.weight(.bold))
                    .foregroundColor(.gray)
                if let isClose = manager.isCurrentlyClose {
                    Text(isClose ? "CLOSE TOGETHER" : "FAR APART")
                        .font(.system(size: 20, weight: .heavy, design: .rounded))
                        .foregroundColor(isClose ? .green : .orange)
                } else {
                    Text("WAITING FOR PEER")
                        .font(.system(size: 18, weight: .bold, design: .rounded))
                        .foregroundColor(.gray)
                }
            }
            Spacer()
            Text("Threshold: \(String(format: "%.1f m", manager.closeThresholdMeters))")
                .font(.caption.weight(.semibold))
                .padding(.horizontal, 10)
                .padding(.vertical, 6)
                .background(Color.white.opacity(0.08))
                .cornerRadius(8)
                .foregroundColor(.white)
        }
        .padding(16)
        .background(Color.white.opacity(0.05))
        .cornerRadius(16)
    }

    // MARK: - Threshold & Haptics Controls
    private var controlsCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("Close / Far Cutoff")
                    .font(.subheadline.weight(.semibold))
                    .foregroundColor(.white)
                Spacer()
                Text(String(format: "%.2f m (%d cm)", manager.closeThresholdMeters, Int(manager.closeThresholdMeters * 100)))
                    .font(.subheadline.weight(.bold))
                    .monospacedDigit()
                    .foregroundColor(themeColor)
            }

            Slider(value: $manager.closeThresholdMeters, in: 0.3...5.0, step: 0.1)
                .tint(themeColor)

            Toggle("Haptic tap when crossing Close/Far", isOn: $manager.hapticsEnabled)
                .font(.footnote)
                .foregroundColor(.white.opacity(0.85))
        }
        .padding(16)
        .background(Color.white.opacity(0.05))
        .cornerRadius(16)
    }

    // MARK: - Optional Laptop Dashboard Webhook
    private var laptopSyncCard: some View {
        DisclosureGroup("Stream UWB Distance to Laptop (Optional)", isExpanded: $showLaptopSync) {
            VStack(alignment: .leading, spacing: 8) {
                Text("Enter your laptop's URL (e.g. http://192.168.1.42:8080/api/uwb) to stream live UWB distance directly to your laptop browser:")
                    .font(.caption)
                    .foregroundColor(.gray)
                    .padding(.top, 6)

                TextField("http://192.168.x.x:8080/api/uwb", text: $manager.laptopWebhookURL)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .keyboardType(.URL)
                    .font(.footnote)
                    .padding(10)
                    .background(Color.black.opacity(0.35))
                    .cornerRadius(8)
                    .foregroundColor(.white)
            }
        }
        .font(.footnote.weight(.semibold))
        .foregroundColor(.white.opacity(0.85))
        .padding(16)
        .background(Color.white.opacity(0.04))
        .cornerRadius(16)
    }
}
