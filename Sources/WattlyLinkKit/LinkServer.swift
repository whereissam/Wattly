#if os(macOS)
import Foundation
import Network

/// Advertises the Mac over Bonjour and answers snapshot requests from the iPhone app.
public final class LinkServer: @unchecked Sendable {
    private let queue = DispatchQueue(label: "tw.wattly.link.server")
    private var listener: NWListener?
    private let lock = NSLock()
    private var code: String
    private let snapshot: @Sendable () -> LinkSnapshot?
    /// Confined to `queue`.
    private var limiter = AttemptLimiter()
    private var openConnections = 0
    private static let maxConnections = 8

    public init(code: String, snapshot: @escaping @Sendable () -> LinkSnapshot?) {
        self.code = code
        self.snapshot = snapshot
    }

    public func setCode(_ newCode: String) {
        lock.lock(); code = newCode; lock.unlock()
        queue.async { self.limiter.reset() }
    }

    private var currentCode: String {
        lock.lock(); defer { lock.unlock() }; return code
    }

    public func start(name: String) throws {
        stop()
        let params = NWParameters.tcp
        params.includePeerToPeer = false
        let l = try NWListener(using: params)
        l.service = NWListener.Service(name: name, type: LinkProtocol.bonjourType)
        l.newConnectionHandler = { [weak self] conn in self?.handle(conn) }
        l.start(queue: queue)
        listener = l
    }

    public func stop() {
        listener?.cancel()
        listener = nil
    }

    /// Runs on `queue` (the listener's queue), as do all callbacks below.
    private func handle(_ conn: NWConnection) {
        guard openConnections < Self.maxConnections else { conn.cancel(); return }
        openConnections += 1
        // Every path ends in cancel(), and .cancelled is reported once, so count down there.
        conn.stateUpdateHandler = { [weak self] state in
            switch state {
            case .failed: conn.cancel()
            case .cancelled: self?.openConnections -= 1
            default: break
            }
        }
        conn.start(queue: queue)
        // Drop connections that never send a request.
        queue.asyncAfter(deadline: .now() + 5) { conn.cancel() }
        conn.receive(minimumIncompleteLength: 1, maximumLength: LinkProtocol.maxRequestBytes) { [weak self] data, _, _, error in
            guard let self, let data, error == nil else { conn.cancel(); return }
            let reply = LinkProtocol.reply(to: data, expectedCode: self.currentCode, limiter: &self.limiter,
                                           snapshot: self.snapshot)
            conn.send(content: reply, contentContext: .finalMessage, isComplete: true, completion: .contentProcessed { _ in
                conn.cancel()
            })
        }
    }
}
#endif
