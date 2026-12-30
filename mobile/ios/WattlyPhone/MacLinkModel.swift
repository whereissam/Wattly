import SwiftUI
import WattlyLinkKit

/// Finds Macs running Wattly and fetches their snapshot while a Mac is open.
@MainActor
final class MacLinkModel: ObservableObject {
    enum Status: Equatable { case idle, loading, ok, wrongCode, locked, unreachable, badReply }

    @Published private(set) var peers: [LinkPeer] = []
    @Published private(set) var snapshot: LinkSnapshot?
    @Published private(set) var status: Status = .idle

    /// The Mac the app keeps polling while it is open (last one opened).
    @Published var activePeerName: String? = UserDefaults.standard.string(forKey: "activeMac") {
        didSet { UserDefaults.standard.set(activePeerName, forKey: "activeMac") }
    }
    /// Bumped when a code is entered so the polling task restarts.
    @Published private(set) var generation = 0

    var activePeer: LinkPeer? { peers.first { $0.name == activePeerName } }

    /// This phone's measured battery, from a fresh snapshot of the active Mac.
    func measuredPhone(now: Date) -> (phone: LinkPhone, mac: String)? {
        guard let s = snapshot, status == .ok, now.timeIntervalSince(s.timestamp) < 30,
              let phones = s.phones, !phones.isEmpty else { return nil }
        let mine = phones.first { $0.productType == DeviceBattery.modelIdentifier } ?? (phones.count == 1 ? phones[0] : nil)
        return mine.map { ($0, s.macName) }
    }

    private let browser = LinkBrowser()
    private static let codesKey = "macPairingCodes"

    func startBrowsing() {
        browser.start { [weak self] peers in
            Task { @MainActor in self?.peers = peers }
        }
    }

    func stopBrowsing() { browser.stop() }

    func code(for peer: LinkPeer) -> String? { codes[peer.name] }

    func setCode(_ code: String, for peer: LinkPeer) {
        var c = codes
        c[peer.name] = code
        UserDefaults.standard.set(c, forKey: Self.codesKey)
        activePeerName = peer.name
        generation += 1
    }

    func forgetCode(for peer: LinkPeer) {
        var c = codes
        c[peer.name] = nil
        UserDefaults.standard.set(c, forKey: Self.codesKey)
        objectWillChange.send()
    }

    private var codes: [String: String] {
        UserDefaults.standard.dictionary(forKey: Self.codesKey) as? [String: String] ?? [:]
    }

    /// Refreshes every few seconds until the task is cancelled (view disappears).
    func poll(_ peer: LinkPeer) async {
        snapshot = nil
        status = .loading
        while !Task.isCancelled {
            guard let code = code(for: peer) else { status = .wrongCode; return }
            switch await LinkClient.fetch(peer.endpoint, code: code) {
            case .success(let s): snapshot = s; status = .ok
            case .failure(.wrongCode): forgetCode(for: peer); status = .wrongCode; return
            case .failure(.locked): status = .locked
            case .failure(.unreachable): status = .unreachable
            case .failure(.badReply): status = .badReply
            }
            try? await Task.sleep(for: .seconds(3))
        }
    }
}
