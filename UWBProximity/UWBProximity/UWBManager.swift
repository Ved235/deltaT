import Foundation
import NearbyInteraction
import CoreBluetooth
import UIKit
import simd

enum ProximityZone: String {
    case veryClose = "VERY CLOSE"
    case close = "CLOSE"
    case medium = "MEDIUM"
    case far = "FAR"
    case searching = "SEARCHING"
}

/// Coordinates Apple U1/U2 Ultra-Wideband (`NISession`) using pure **CoreBluetooth BLE**
/// for `NIDiscoveryToken` exchange — completely bypassing Wi-Fi / Bonjour `.local.` mDNS
/// so it works instantly even on university / hackathon Wi-Fi with AP client isolation!
@MainActor
final class UWBManager: NSObject, ObservableObject {
    // MARK: - Published UI State
    @Published var isUWBSupported: Bool = true
    @Published var supportsDirection: Bool = true
    @Published var localPeerName: String = ""
    @Published var connectedPeerName: String? = nil
    @Published var statusMessage: String = "Scanning via Bluetooth LE..."
    @Published var isRangingActive: Bool = false

    @Published var distanceMeters: Float? = nil
    @Published var azimuthRadians: Float? = nil
    @Published var directionVector: simd_float3? = nil

    @Published var closeThresholdMeters: Double = 1.5
    @Published var hapticsEnabled: Bool = true
    @Published var distanceHistory: [Float] = []
    @Published var laptopWebhookURL: String = ""

    // MARK: - BLE Service & Characteristic UUIDs
    private let serviceUUID    = CBUUID(string: "7B4E2001-9F42-4C68-8E1A-000000000001")
    private let tokenReadUUID  = CBUUID(string: "7B4E2002-9F42-4C68-8E1A-000000000001")
    private let tokenWriteUUID = CBUUID(string: "7B4E2003-9F42-4C68-8E1A-000000000001")

    // MARK: - CoreBluetooth & NearbyInteraction State
    private var centralManager: CBCentralManager!
    private var peripheralManager: CBPeripheralManager!
    private var tokenReadCharacteristic: CBMutableCharacteristic?
    private var discoveredPeripherals: [UUID: CBPeripheral] = [:]
    private var incomingWriteBuffers: [UUID: Data] = [:]

    private var niSession: NISession?
    private var myTokenPayload: Data?
    private var peerDiscoveryToken: NIDiscoveryToken?

    private var lastBinaryStateIsClose: Bool? = nil
    private var lastWebhookSentAt: Date = .distantPast
    private let impactGenerator = UIImpactFeedbackGenerator(style: .medium)

    /// Wire envelope serialized into BLE GATT reads/writes
    private struct WirePayload: Codable {
        let name: String
        let tokenData: Data
    }

    override init() {
        super.init()
        checkHardwareCapabilities()
        setupPeerIdentity()
        startDiscoveryAndSession()
    }

    private func checkHardwareCapabilities() {
        let caps = NISession.deviceCapabilities
        isUWBSupported = caps.supportsPreciseDistanceMeasurement
        supportsDirection = caps.supportsDirectionMeasurement
        if !isUWBSupported {
            statusMessage = "This iPhone lacks a UWB (U1/U2) chip."
        }
    }

    private func setupPeerIdentity() {
        let key = "UWBProximity.UniquePeerName"
        if let saved = UserDefaults.standard.string(forKey: key) {
            localPeerName = saved
        } else {
            let suffix = String(format: "%04X", Int.random(in: 0...0xFFFF))
            let generated = "iPhone-\(suffix)"
            UserDefaults.standard.set(generated, forKey: key)
            localPeerName = generated
        }
    }

    func startDiscoveryAndSession() {
        guard isUWBSupported else { return }
        stopAll()

        prepareFreshNISession()

        centralManager = CBCentralManager(delegate: self, queue: nil)
        peripheralManager = CBPeripheralManager(delegate: self, queue: nil)
        statusMessage = "Scanning for 2nd iPhone over Bluetooth..."
    }

    private func prepareFreshNISession() {
        niSession?.invalidate()
        let session = NISession()
        session.delegate = self
        niSession = session
        isRangingActive = false

        if let token = session.discoveryToken,
           let archived = try? NSKeyedArchiver.archivedData(withRootObject: token, requiringSecureCoding: true),
           let encoded = try? JSONEncoder().encode(WirePayload(name: localPeerName, tokenData: archived)) {
            // Prefix with 2-byte big-endian length header so chunked BLE writes reassemble cleanly
            var framed = Data()
            var lenBE = UInt16(encoded.count).bigEndian
            withUnsafeBytes(of: &lenBE) { framed.append(contentsOf: $0) }
            framed.append(encoded)
            myTokenPayload = framed

            // Notify any subscribed central if peripheral GATT is already live
            if let char = tokenReadCharacteristic, peripheralManager?.state == .poweredOn {
                peripheralManager.updateValue(encoded, for: char, onSubscribedCentrals: nil)
            }
        }
    }

    func stopAll() {
        if centralManager?.state == .poweredOn {
            centralManager.stopScan()
            for p in discoveredPeripherals.values {
                centralManager.cancelPeripheralConnection(p)
            }
        }
        if peripheralManager?.state == .poweredOn {
            peripheralManager.stopAdvertising()
            peripheralManager.removeAllServices()
        }
        discoveredPeripherals.removeAll()
        incomingWriteBuffers.removeAll()
        niSession?.invalidate()
        niSession = nil
        peerDiscoveryToken = nil
        connectedPeerName = nil
        distanceMeters = nil
        azimuthRadians = nil
        directionVector = nil
        isRangingActive = false
    }

    // MARK: - Computed Helpers
    var currentZone: ProximityZone {
        guard let d = distanceMeters else { return .searching }
        let dist = Double(d)
        if dist <= closeThresholdMeters * 0.4 {
            return .veryClose
        } else if dist <= closeThresholdMeters {
            return .close
        } else if dist <= closeThresholdMeters * 2.2 {
            return .medium
        } else {
            return .far
        }
    }

    var isCurrentlyClose: Bool? {
        guard let d = distanceMeters else { return nil }
        return Double(d) <= closeThresholdMeters
    }

    // MARK: - Apply Received Peer Token (Idempotent)
    private func acceptPeerWireData(_ rawJSON: Data) {
        guard let wire = try? JSONDecoder().decode(WirePayload.self, from: rawJSON),
              let token = try? NSKeyedUnarchiver.unarchivedObject(
                ofClass: NIDiscoveryToken.self,
                from: wire.tokenData
              ) else {
            return
        }

        connectedPeerName = wire.name

        // Avoid restarting NISession if we are already actively ranging with this exact token
        if peerDiscoveryToken == token && isRangingActive {
            return
        }

        peerDiscoveryToken = token
        if niSession == nil {
            prepareFreshNISession()
        }
        let config = NINearbyPeerConfiguration(peerToken: token)
        niSession?.run(config)
        isRangingActive = true
        statusMessage = "UWB Locked with \(wire.name)"
    }

    private func rawUnframedJSON() -> Data? {
        guard let framed = myTokenPayload, framed.count > 2 else { return nil }
        return framed.subdata(in: 2..<framed.count)
    }

    private func postToLaptopIfConfigured(distance: Float) {
        let trimmed = laptopWebhookURL.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty,
              let url = URL(string: trimmed),
              Date().timeIntervalSince(lastWebhookSentAt) >= 0.2 else { return }

        lastWebhookSentAt = Date()
        var req = URLRequest(url: url)
        req.httpMethod = "POST"
        req.timeoutInterval = 1.5
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")

        let payload: [String: Any] = [
            "localPhone": localPeerName,
            "peerPhone": connectedPeerName ?? "Peer",
            "distanceMeters": round(Double(distance) * 1000) / 1000,
            "isClose": Double(distance) <= closeThresholdMeters,
            "zone": currentZone.rawValue,
            "timestamp": Date().timeIntervalSince1970,
        ]
        req.httpBody = try? JSONSerialization.data(withJSONObject: payload)
        URLSession.shared.dataTask(with: req).resume()
    }
}

// MARK: - CBCentralManagerDelegate & CBPeripheralDelegate (BLE Scanner / Reader / Writer)
extension UWBManager: CBCentralManagerDelegate, CBPeripheralDelegate {
    nonisolated func centralManagerDidUpdateState(_ central: CBCentralManager) {
        Task { @MainActor in
            switch central.state {
            case .poweredOn:
                central.scanForPeripherals(
                    withServices: [self.serviceUUID],
                    options: [CBCentralManagerScanOptionAllowDuplicatesKey: false]
                )
            case .poweredOff:
                self.statusMessage = "Turn ON Bluetooth in Control Center / Settings"
            case .unauthorized:
                self.statusMessage = "Allow Bluetooth permission in Settings > UWB Proximity"
            default:
                break
            }
        }
    }

    nonisolated func centralManager(_ central: CBCentralManager, didDiscover peripheral: CBPeripheral, advertisementData: [String : Any], rssi RSSI: NSNumber) {
        Task { @MainActor in
            if self.discoveredPeripherals[peripheral.identifier] == nil {
                self.discoveredPeripherals[peripheral.identifier] = peripheral
                peripheral.delegate = self
                self.statusMessage = "Found 2nd iPhone via BLE — exchanging UWB token..."
                central.connect(peripheral, options: nil)
            }
        }
    }

    nonisolated func centralManager(_ central: CBCentralManager, didConnect peripheral: CBPeripheral) {
        Task { @MainActor in
            peripheral.discoverServices([self.serviceUUID])
        }
    }

    nonisolated func centralManager(_ central: CBCentralManager, didFailToConnect peripheral: CBPeripheral, error: Error?) {
        Task { @MainActor in
            self.discoveredPeripherals.removeValue(forKey: peripheral.identifier)
        }
    }

    nonisolated func centralManager(_ central: CBCentralManager, didDisconnectPeripheral peripheral: CBPeripheral, error: Error?) {
        Task { @MainActor in
            self.discoveredPeripherals.removeValue(forKey: peripheral.identifier)
            // Keep scanning in case peer restarts
            if central.state == .poweredOn {
                central.scanForPeripherals(withServices: [self.serviceUUID], options: nil)
            }
        }
    }

    nonisolated func peripheral(_ peripheral: CBPeripheral, didDiscoverServices error: Error?) {
        Task { @MainActor in
            guard let services = peripheral.services else { return }
            for svc in services where svc.uuid == self.serviceUUID {
                peripheral.discoverCharacteristics([self.tokenReadUUID, self.tokenWriteUUID], for: svc)
            }
        }
    }

    nonisolated func peripheral(_ peripheral: CBPeripheral, didDiscoverCharacteristicsFor service: CBService, error: Error?) {
        Task { @MainActor in
            guard let chars = service.characteristics else { return }
            for char in chars {
                if char.uuid == self.tokenReadUUID {
                    // 1) Read peer's UWB DiscoveryToken (CoreBluetooth automatically handles multi-blob long reads!)
                    peripheral.readValue(for: char)
                    peripheral.setNotifyValue(true, for: char)
                } else if char.uuid == self.tokenWriteUUID, let framed = self.myTokenPayload {
                    // 2) Push our framed UWB DiscoveryToken to peer (chunked safely to fit any ATT MTU!)
                    let maxChunk = max(20, peripheral.maximumWriteValueLength(for: .withResponse))
                    var offset = 0
                    while offset < framed.count {
                        let end = min(offset + maxChunk, framed.count)
                        let slice = framed.subdata(in: offset..<end)
                        peripheral.writeValue(slice, for: char, type: .withResponse)
                        offset = end
                    }
                }
            }
        }
    }

    nonisolated func peripheral(_ peripheral: CBPeripheral, didUpdateValueFor characteristic: CBCharacteristic, error: Error?) {
        Task { @MainActor in
            guard characteristic.uuid == self.tokenReadUUID,
                  let data = characteristic.value else { return }
            self.acceptPeerWireData(data)
        }
    }
}

// MARK: - CBPeripheralManagerDelegate (BLE GATT Advertiser)
extension UWBManager: CBPeripheralManagerDelegate {
    nonisolated func peripheralManagerDidUpdateState(_ peripheral: CBPeripheralManager) {
        Task { @MainActor in
            guard peripheral.state == .poweredOn else { return }

            let readChar = CBMutableCharacteristic(
                type: self.tokenReadUUID,
                properties: [.read, .notify],
                value: nil, // Dynamic read to support arbitrary offset blob reads
                permissions: [.readable]
            )
            let writeChar = CBMutableCharacteristic(
                type: self.tokenWriteUUID,
                properties: [.write],
                value: nil,
                permissions: [.writeable]
            )
            self.tokenReadCharacteristic = readChar

            let service = CBMutableService(type: self.serviceUUID, primary: true)
            service.characteristics = [readChar, writeChar]
            peripheral.removeAllServices()
            peripheral.add(service)
        }
    }

    nonisolated func peripheralManager(_ peripheral: CBPeripheralManager, didAdd service: CBService, error: Error?) {
        Task { @MainActor in
            guard error == nil else { return }
            peripheral.startAdvertising([
                CBAdvertisementDataServiceUUIDsKey: [self.serviceUUID],
                CBAdvertisementDataLocalNameKey: "UWB"
            ])
        }
    }

    nonisolated func peripheralManager(_ peripheral: CBPeripheralManager, didReceiveRead request: CBATTRequest) {
        Task { @MainActor in
            guard request.characteristic.uuid == self.tokenReadUUID,
                  let data = self.rawUnframedJSON() else {
                peripheral.respond(to: request, withResult: .attributeNotFound)
                return
            }
            if request.offset > data.count {
                peripheral.respond(to: request, withResult: .invalidOffset)
                return
            }
            request.value = data.subdata(in: request.offset..<data.count)
            peripheral.respond(to: request, withResult: .success)
        }
    }

    nonisolated func peripheralManager(_ peripheral: CBPeripheralManager, didReceiveWrite requests: [CBATTRequest]) {
        Task { @MainActor in
            for req in requests where req.characteristic.uuid == self.tokenWriteUUID {
                if let chunk = req.value {
                    let cid = req.central.identifier
                    var buf = self.incomingWriteBuffers[cid] ?? Data()
                    buf.append(chunk)

                    // Check if full length-prefixed frame has arrived
                    if buf.count >= 2 {
                        let expectedLen = Int(UInt16(buf[0]) << 8 | UInt16(buf[1]))
                        if buf.count >= 2 + expectedLen {
                            let jsonSlice = buf.subdata(in: 2..<(2 + expectedLen))
                            self.incomingWriteBuffers.removeValue(forKey: cid)
                            self.acceptPeerWireData(jsonSlice)
                        } else {
                            self.incomingWriteBuffers[cid] = buf
                        }
                    } else {
                        self.incomingWriteBuffers[cid] = buf
                    }
                }
                peripheral.respond(to: req, withResult: .success)
            }
        }
    }
}

// MARK: - NISessionDelegate (Ultra-Wideband Ranging)
extension UWBManager: NISessionDelegate {
    nonisolated func session(_ session: NISession, didUpdate nearbyObjects: [NINearbyObject]) {
        Task { @MainActor in
            guard let peerToken = self.peerDiscoveryToken,
                  let obj = nearbyObjects.first(where: { $0.discoveryToken == peerToken }) else {
                return
            }

            if let dist = obj.distance {
                self.distanceMeters = dist
                self.isRangingActive = true
                self.distanceHistory.append(dist)
                if self.distanceHistory.count > 60 {
                    self.distanceHistory.removeFirst()
                }

                let nowClose = Double(dist) <= self.closeThresholdMeters
                if let prev = self.lastBinaryStateIsClose, prev != nowClose, self.hapticsEnabled {
                    self.impactGenerator.impactOccurred()
                }
                self.lastBinaryStateIsClose = nowClose
                self.postToLaptopIfConfigured(distance: dist)
            }

            if let dir = obj.direction {
                self.directionVector = dir
                self.azimuthRadians = atan2(dir.x, -dir.z)
            } else {
                self.directionVector = nil
                self.azimuthRadians = nil
            }
        }
    }

    nonisolated func session(_ session: NISession, didRemove nearbyObjects: [NINearbyObject], reason: NINearbyObject.RemovalReason) {
        Task { @MainActor in
            self.distanceMeters = nil
            self.azimuthRadians = nil
            self.isRangingActive = false
            self.statusMessage = "UWB peer out of range or paused — rescanning..."
            self.startDiscoveryAndSession()
        }
    }

    nonisolated func sessionWasSuspended(_ session: NISession) {
        Task { @MainActor in
            self.statusMessage = "UWB paused (keep app open on screen)"
            self.isRangingActive = false
        }
    }

    nonisolated func sessionSuspensionEnded(_ session: NISession) {
        Task { @MainActor in
            if let token = self.peerDiscoveryToken {
                session.run(NINearbyPeerConfiguration(peerToken: token))
                self.statusMessage = "UWB resumed"
            } else {
                self.startDiscoveryAndSession()
            }
        }
    }

    nonisolated func session(_ session: NISession, didInvalidateWith error: Error) {
        Task { @MainActor in
            self.isRangingActive = false
            self.distanceMeters = nil
            self.statusMessage = "Recovering UWB session..."
            try? await Task.sleep(nanoseconds: 500_000_000)
            self.startDiscoveryAndSession()
        }
    }
}
