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

    public init(code: String, snapshot: @escaping @Sendable () -> LinkSnapshot?) {
        self.code = code
        self.snapshot = snapshot
    }

    public func setCode(_ newCode: String) {
        lock.lock(); code = newCode; lock.unlock()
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

    private func handle(_ conn: NWConnection) {
        conn.start(queue: queue)
        // Drop connections that never send a request.
        queue.asyncAfter(deadline: .now() + 5) { conn.cancel() }
        conn.receive(minimumIncompleteLength: 1, maximumLength: LinkProtocol.maxRequestBytes) { [weak self] data, _, _, error in
            guard let self, let data, error == nil else { conn.cancel(); return }
            let reply = LinkProtocol.reply(to: data, expectedCode: self.currentCode, snapshot: self.snapshot)
            conn.send(content: reply, contentContext: .finalMessage, isComplete: true, completion: .contentProcessed { _ in
                conn.cancel()
            })
        }
    }
}
#endif
