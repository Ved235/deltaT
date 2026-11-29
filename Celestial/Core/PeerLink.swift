import MultipeerConnectivity
#if canImport(UIKit)
import UIKit
#endif

/// Phone-to-phone link over MultipeerConnectivity (Wi-Fi / peer-to-peer Wi-Fi / Bluetooth).
/// The host advertises its room code; the joiner only invites a host whose code matches.
final class PeerLink: NSObject {
    enum Event { case connected(isHost: Bool), disconnected, message(Message) }

    var onEvent: (Event) -> Void = { _ in }
    private static let service = "celestial"
    private let peer: MCPeerID
    private let session: MCSession
    private var advertiser: MCNearbyServiceAdvertiser?
    private var browser: MCNearbyServiceBrowser?
    private var code = ""
    private var isHost = false
    private var wasConnected = false

    override init() {
        #if canImport(UIKit)
        peer = MCPeerID(displayName: UIDevice.current.name)
        #else
        peer = MCPeerID(displayName: Host.current().localizedName ?? "Mac")
        #endif
        session = MCSession(peer: peer, securityIdentity: nil, encryptionPreference: .required)
        super.init()
        session.delegate = self
    }

    func host(code: String) {
        reset(code: code, host: true)
        let a = MCNearbyServiceAdvertiser(peer: peer, discoveryInfo: ["code": code], serviceType: Self.service)
        a.delegate = self
        a.startAdvertisingPeer()
        advertiser = a
    }

    func join(code: String) {
        reset(code: code, host: false)
        let b = MCNearbyServiceBrowser(peer: peer, serviceType: Self.service)
        b.delegate = self
        b.startBrowsingForPeers()
        browser = b
    }

    func leave() { stopDiscovery(); session.disconnect(); wasConnected = false }

    func send(_ m: Message) {
        guard !session.connectedPeers.isEmpty, let data = try? JSONEncoder().encode(m) else { return }
        try? session.send(data, toPeers: session.connectedPeers, with: .reliable)
    }

    private func reset(code: String, host: Bool) { leave(); self.code = code; isHost = host }
    private func stopDiscovery() {
        advertiser?.stopAdvertisingPeer(); advertiser = nil
        browser?.stopBrowsingForPeers(); browser = nil
    }
    private func emit(_ e: Event) { DispatchQueue.main.async { self.onEvent(e) } }
}

extension PeerLink: MCSessionDelegate {
    func session(_ session: MCSession, peer peerID: MCPeerID, didChange state: MCSessionState) {
        DispatchQueue.main.async { [self] in
            switch state {
            case .connected where !wasConnected:     // one partner per room; ignore duplicate peers
                wasConnected = true
                stopDiscovery()
                onEvent(.connected(isHost: isHost))
            case .notConnected where wasConnected:
                wasConnected = false
                onEvent(.disconnected)
            default: break
            }
        }
    }

    func session(_ session: MCSession, didReceive data: Data, fromPeer peerID: MCPeerID) {
        if let m = try? JSONDecoder().decode(Message.self, from: data) { emit(.message(m)) }
    }

    func session(_ session: MCSession, didReceive stream: InputStream, withName streamName: String, fromPeer peerID: MCPeerID) {}
    func session(_ session: MCSession, didStartReceivingResourceWithName resourceName: String, fromPeer peerID: MCPeerID, with progress: Progress) {}
    func session(_ session: MCSession, didFinishReceivingResourceWithName resourceName: String, fromPeer peerID: MCPeerID, at localURL: URL?, withError error: Error?) {}
}

extension PeerLink: MCNearbyServiceAdvertiserDelegate {
    func advertiser(_ advertiser: MCNearbyServiceAdvertiser, didReceiveInvitationFromPeer peerID: MCPeerID,
                    withContext context: Data?, invitationHandler: @escaping (Bool, MCSession?) -> Void) {
        let ok = context.flatMap { String(data: $0, encoding: .utf8) } == code && session.connectedPeers.isEmpty
        invitationHandler(ok, ok ? session : nil)
    }
}

extension PeerLink: MCNearbyServiceBrowserDelegate {
    func browser(_ browser: MCNearbyServiceBrowser, foundPeer peerID: MCPeerID, withDiscoveryInfo info: [String: String]?) {
        guard info?["code"] == code, session.connectedPeers.isEmpty else { return }
        browser.invitePeer(peerID, to: session, withContext: Data(code.utf8), timeout: 20)
    }
    func browser(_ browser: MCNearbyServiceBrowser, lostPeer peerID: MCPeerID) {}
}
