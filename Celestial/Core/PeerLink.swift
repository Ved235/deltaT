import CoreBluetooth
import Foundation

/// Direct phone-to-phone Bluetooth Low Energy link (bypasses Wi-Fi / mDNS client isolation).
/// Encodes the 4-letter room code into a 128-bit BLE Service UUID so the Joiner discovers
/// only the matching Host in milliseconds, even on isolated campus/hackathon Wi-Fi or offline.
final class PeerLink: NSObject {
    enum Event { case connected(isHost: Bool), disconnected, message(Message) }

    var onEvent: (Event) -> Void = { _ in }

    private enum Mode: Equatable {
        case idle
        case hosting(String)
        case joining(String)
    }

    private static let hostToJoinerUUID = CBUUID(string: "CE1E57A1-0002-4C68-8E1A-000000000001") // .read, .notify
    private static let joinerToHostUUID = CBUUID(string: "CE1E57A1-0003-4C68-8E1A-000000000001") // .write

    private var mode: Mode = .idle
    private var wasConnected = false

    // Message-level queue (coalesces high-rate .alignment / .status / .distance updates!)
    private var pendingMessages: [Message] = []
    private var activeChunks: [Data] = []

    // Host (BLE Peripheral) state
    private var peripheralManager: CBPeripheralManager?
    private var notifyChar: CBMutableCharacteristic?
    private var subscribedCentral: CBCentral?

    // Joiner (BLE Central) state
    private var centralManager: CBCentralManager?
    private var connectedPeripheral: CBPeripheral?
    private var writeChar: CBCharacteristic?
    private var joinerWriteInFlight = false

    // Reassembly buffer for length-prefixed JSON stream ([UInt32 big-endian length] + utf8 json)
    private var rxBuffer = Data()

    override init() {
        super.init()
    }

    func host(code: String) {
        let clean = Self.normalizeCode(code)
        teardown()
        mode = .hosting(clean)
        peripheralManager = CBPeripheralManager(delegate: self, queue: .main)
    }

    func join(code: String) {
        let clean = Self.normalizeCode(code)
        teardown()
        mode = .joining(clean)
        centralManager = CBCentralManager(delegate: self, queue: .main)
    }

    func leave() {
        teardown()
    }

    func send(_ m: Message) {
        guard wasConnected else { return }
        enqueueMessage(m)
        pumpOutbound()
    }

    // MARK: - Helpers

    private static func normalizeCode(_ raw: String) -> String {
        let letters = raw.uppercased().filter { $0.isASCII && $0.isLetter }
        return String(letters.prefix(4)).padding(toLength: 4, withPad: "X", startingAt: 0)
    }

    private static func serviceUUID(for code: String) -> CBUUID {
        let clean = normalizeCode(code)
        let hex = clean.utf8.map { String(format: "%02X", $0) }.joined()
        return CBUUID(string: "CE1E57A1-0001-4C68-8E1A-0000\(hex)")
    }

    /// Coalesces ephemeral telemetry (.alignment, .distance, playing .status) so 30-60 Hz UWB hand
    /// motion during Comms never builds a BLE backlog, while keeping all control messages lossless.
    private func enqueueMessage(_ m: Message) {
        switch m {
        case .alignment:
            if let idx = pendingMessages.firstIndex(where: { if case .alignment = $0 { return true }; return false }) {
                pendingMessages[idx] = m
                return
            }
        case .distance:
            if let idx = pendingMessages.firstIndex(where: { if case .distance = $0 { return true }; return false }) {
                pendingMessages[idx] = m
                return
            }
        case .status(let s) where s.phase == .playing:
            if let idx = pendingMessages.firstIndex(where: {
                if case .status(let old) = $0, old.phase == .playing { return true }
                return false
            }) {
                pendingMessages[idx] = m
                return
            }
        default:
            break
        }
        pendingMessages.append(m)
    }

    private func frameAndSlice(_ m: Message, chunkSize: Int) -> [Data] {
        guard let payload = try? JSONEncoder().encode(m) else { return [] }
        var framed = Data(capacity: 4 + payload.count)
        var lenBE = UInt32(payload.count).bigEndian
        withUnsafeBytes(of: &lenBE) { framed.append(contentsOf: $0) }
        framed.append(payload)

        var chunks: [Data] = []
        var offset = 0
        while offset < framed.count {
            let end = min(offset + chunkSize, framed.count)
            chunks.append(Data(framed[offset..<end]))
            offset = end
        }
        return chunks
    }

    private func pumpOutbound() {
        switch mode {
        case .hosting:
            guard let pm = peripheralManager,
                  pm.state == .poweredOn,
                  let char = notifyChar,
                  let central = subscribedCentral else { return }
            let mtu = max(20, min(480, central.maximumUpdateValueLength))

            while true {
                if activeChunks.isEmpty {
                    guard !pendingMessages.isEmpty else { break }
                    let nextMsg = pendingMessages.removeFirst()
                    activeChunks = frameAndSlice(nextMsg, chunkSize: mtu)
                    if activeChunks.isEmpty { continue }
                }
                let chunk = activeChunks[0]
                if pm.updateValue(chunk, for: char, onSubscribedCentrals: [central]) {
                    activeChunks.removeFirst()
                } else {
                    // TX buffer full; `peripheralManagerIsReady(toUpdateSubscribers:)` will resume
                    break
                }
            }

        case .joining:
            guard !joinerWriteInFlight,
                  let peripheral = connectedPeripheral,
                  peripheral.state == .connected,
                  let char = writeChar else { return }
            let mtu = max(20, min(480, peripheral.maximumWriteValueLength(for: .withResponse)))

            if activeChunks.isEmpty {
                while activeChunks.isEmpty && !pendingMessages.isEmpty {
                    let nextMsg = pendingMessages.removeFirst()
                    activeChunks = frameAndSlice(nextMsg, chunkSize: mtu)
                }
            }
            guard let chunk = activeChunks.first else { return }
            activeChunks.removeFirst()
            joinerWriteInFlight = true
            peripheral.writeValue(chunk, for: char, type: .withResponse)

        case .idle:
            break
        }
    }

    private func feedRxBytes(_ chunk: Data) {
        rxBuffer.append(chunk)
        while rxBuffer.count >= 4 {
            let i0 = rxBuffer.startIndex
            let b0 = UInt32(rxBuffer[i0])
            let b1 = UInt32(rxBuffer[i0 + 1])
            let b2 = UInt32(rxBuffer[i0 + 2])
            let b3 = UInt32(rxBuffer[i0 + 3])
            let msgLen = Int((b0 << 24) | (b1 << 16) | (b2 << 8) | b3)

            if msgLen <= 0 || msgLen > 262_144 {
                rxBuffer.removeAll()
                break
            }
            guard rxBuffer.count >= 4 + msgLen else { break }

            let payloadStart = i0 + 4
            let payloadEnd = payloadStart + msgLen
            let payload = Data(rxBuffer[payloadStart..<payloadEnd])
            rxBuffer.removeSubrange(i0..<payloadEnd)
            if rxBuffer.isEmpty { rxBuffer = Data() } // reset startIndex to 0 cleanly

            if let decoded = try? JSONDecoder().decode(Message.self, from: payload) {
                onEvent(.message(decoded))
                if mode == .idle { return }
            }
        }
    }

    private func teardown() {
        mode = .idle
        wasConnected = false
        rxBuffer = Data()
        pendingMessages.removeAll()
        activeChunks.removeAll()
        joinerWriteInFlight = false

        if let pm = peripheralManager {
            pm.delegate = nil
            if pm.state == .poweredOn {
                pm.stopAdvertising()
                pm.removeAllServices()
            }
        }
        peripheralManager = nil
        notifyChar = nil
        subscribedCentral = nil

        if let cm = centralManager {
            cm.delegate = nil
            if cm.state == .poweredOn {
                cm.stopScan()
                if let p = connectedPeripheral {
                    p.delegate = nil
                    cm.cancelPeripheralConnection(p)
                }
            }
        }
        centralManager = nil
        connectedPeripheral = nil
        writeChar = nil
    }

    private func handleUnexpectedDisconnect() {
        guard wasConnected else { return }
        wasConnected = false
        rxBuffer = Data()
        pendingMessages.removeAll()
        activeChunks.removeAll()
        joinerWriteInFlight = false
        onEvent(.disconnected)
    }
}

// MARK: - Host (CBPeripheralManagerDelegate)
extension PeerLink: CBPeripheralManagerDelegate {
    func peripheralManagerDidUpdateState(_ peripheral: CBPeripheralManager) {
        guard case .hosting(let code) = mode, peripheral.state == .poweredOn else { return }

        let txChar = CBMutableCharacteristic(
            type: Self.hostToJoinerUUID,
            properties: [.read, .notify],
            value: nil,
            permissions: [.readable]
        )
        let rxChar = CBMutableCharacteristic(
            type: Self.joinerToHostUUID,
            properties: [.write, .writeWithoutResponse],
            value: nil,
            permissions: [.writeable]
        )
        notifyChar = txChar

        let svcUUID = Self.serviceUUID(for: code)
        let service = CBMutableService(type: svcUUID, primary: true)
        service.characteristics = [txChar, rxChar]
        peripheral.removeAllServices()
        peripheral.add(service)
    }

    func peripheralManager(_ peripheral: CBPeripheralManager, didAdd service: CBService, error: Error?) {
        guard error == nil, case .hosting(let code) = mode else { return }
        peripheral.startAdvertising([
            CBAdvertisementDataServiceUUIDsKey: [Self.serviceUUID(for: code)]
        ])
    }

    func peripheralManager(_ peripheral: CBPeripheralManager, central: CBCentral, didSubscribeTo characteristic: CBCharacteristic) {
        guard characteristic.uuid == Self.hostToJoinerUUID, !wasConnected else { return }
        subscribedCentral = central
        wasConnected = true
        peripheral.stopAdvertising()
        onEvent(.connected(isHost: true))
    }

    func peripheralManager(_ peripheral: CBPeripheralManager, central: CBCentral, didUnsubscribeFrom characteristic: CBCharacteristic) {
        guard central.identifier == subscribedCentral?.identifier else { return }
        subscribedCentral = nil
        handleUnexpectedDisconnect()
    }

    func peripheralManagerIsReady(toUpdateSubscribers peripheral: CBPeripheralManager) {
        pumpOutbound()
    }

    func peripheralManager(_ peripheral: CBPeripheralManager, didReceiveRead request: CBATTRequest) {
        request.value = Data()
        peripheral.respond(to: request, withResult: .success)
    }

    func peripheralManager(_ peripheral: CBPeripheralManager, didReceiveWrite requests: [CBATTRequest]) {
        // Apple CoreBluetooth spec: process all requests in the batch, then call `respond(to:withResult:)`
        // EXACTLY ONCE passing `requests[0]` (calling respond multiple times corrupts/crashes CBPeripheralManager!).
        guard let first = requests.first else { return }
        var chunks: [Data] = []
        for req in requests where req.characteristic.uuid == Self.joinerToHostUUID {
            if let val = req.value { chunks.append(val) }
        }
        peripheral.respond(to: first, withResult: .success)
        for c in chunks {
            feedRxBytes(c)
        }
    }
}

// MARK: - Joiner (CBCentralManagerDelegate & CBPeripheralDelegate)
extension PeerLink: CBCentralManagerDelegate, CBPeripheralDelegate {
    func centralManagerDidUpdateState(_ central: CBCentralManager) {
        guard case .joining(let code) = mode, central.state == .poweredOn else { return }
        central.scanForPeripherals(withServices: [Self.serviceUUID(for: code)], options: nil)
    }

    func centralManager(_ central: CBCentralManager, didDiscover peripheral: CBPeripheral, advertisementData: [String : Any], rssi RSSI: NSNumber) {
        guard connectedPeripheral == nil, case .joining = mode else { return }
        connectedPeripheral = peripheral
        peripheral.delegate = self
        central.stopScan()
        central.connect(peripheral, options: nil)
    }

    func centralManager(_ central: CBCentralManager, didConnect peripheral: CBPeripheral) {
        guard case .joining(let code) = mode else { return }
        peripheral.discoverServices([Self.serviceUUID(for: code)])
    }

    func centralManager(_ central: CBCentralManager, didFailToConnect peripheral: CBPeripheral, error: Error?) {
        connectedPeripheral = nil
        if case .joining(let code) = mode, central.state == .poweredOn {
            central.scanForPeripherals(withServices: [Self.serviceUUID(for: code)], options: nil)
        }
    }

    func centralManager(_ central: CBCentralManager, didDisconnectPeripheral peripheral: CBPeripheral, error: Error?) {
        connectedPeripheral = nil
        writeChar = nil
        joinerWriteInFlight = false
        if wasConnected {
            handleUnexpectedDisconnect()
        } else if case .joining(let code) = mode, central.state == .poweredOn {
            central.scanForPeripherals(withServices: [Self.serviceUUID(for: code)], options: nil)
        }
    }

    func peripheral(_ peripheral: CBPeripheral, didDiscoverServices error: Error?) {
        guard case .joining(let code) = mode,
              let svc = peripheral.services?.first(where: { $0.uuid == Self.serviceUUID(for: code) }) else { return }
        peripheral.discoverCharacteristics([Self.hostToJoinerUUID, Self.joinerToHostUUID], for: svc)
    }

    func peripheral(_ peripheral: CBPeripheral, didDiscoverCharacteristicsFor service: CBService, error: Error?) {
        guard let chars = service.characteristics else { return }
        for c in chars where c.uuid == Self.joinerToHostUUID {
            writeChar = c
        }
        for c in chars where c.uuid == Self.hostToJoinerUUID {
            peripheral.setNotifyValue(true, for: c)
        }
    }

    func peripheral(_ peripheral: CBPeripheral, didUpdateNotificationStateFor characteristic: CBCharacteristic, error: Error?) {
        guard error == nil,
              characteristic.uuid == Self.hostToJoinerUUID,
              characteristic.isNotifying,
              writeChar != nil,
              !wasConnected else { return }
        wasConnected = true
        onEvent(.connected(isHost: false))
    }

    func peripheral(_ peripheral: CBPeripheral, didUpdateValueFor characteristic: CBCharacteristic, error: Error?) {
        guard error == nil, characteristic.uuid == Self.hostToJoinerUUID, let val = characteristic.value else { return }
        feedRxBytes(val)
    }

    func peripheral(_ peripheral: CBPeripheral, didWriteValueFor characteristic: CBCharacteristic, error: Error?) {
        joinerWriteInFlight = false
        if error != nil {
            activeChunks.removeAll()
        }
        pumpOutbound()
    }
}
