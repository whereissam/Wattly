import Foundation
import Network

/// A Mac found on the local network.
public struct LinkPeer: Hashable, Sendable, Identifiable {
    public let name: String
    public let endpoint: NWEndpoint
    public var id: String { name }
}

/// Finds Macs running Wattly over Bonjour.
public final class LinkBrowser: @unchecked Sendable {
    private let queue = DispatchQueue(label: "tw.wattly.link.browser")
    private var browser: NWBrowser?

    public init() {}

    public func start(onChange: @escaping @Sendable ([LinkPeer]) -> Void) {
        stop()
        let b = NWBrowser(for: .bonjour(type: LinkProtocol.bonjourType, domain: nil), using: .tcp)
        b.browseResultsChangedHandler = { results, _ in
            let peers = results.compactMap { r -> LinkPeer? in
                if case let .service(name, _, _, _) = r.endpoint { return LinkPeer(name: name, endpoint: r.endpoint) }
                return nil
            }.sorted { $0.name < $1.name }
            onChange(peers)
        }
        b.start(queue: queue)
        browser = b
    }

    public func stop() {
        browser?.cancel()
        browser = nil
    }
}

/// One request/reply round trip to a Mac.
public enum LinkClient {
    public static func fetch(_ endpoint: NWEndpoint, code: String, timeout: TimeInterval = 5) async -> Result<LinkSnapshot, LinkClientFailure> {
        await withCheckedContinuation { cont in
            FetchOperation(endpoint: endpoint, code: code, timeout: timeout, continuation: cont).start()
        }
    }
}

/// State for one fetch; every callback runs on `queue`, so the mutable fields are confined to it.
private final class FetchOperation: @unchecked Sendable {
    private let queue = DispatchQueue(label: "tw.wattly.link.client")
    private let conn: NWConnection
    private let code: String
    private let timeout: TimeInterval
    private var buffer = Data()
    private var cont: CheckedContinuation<Result<LinkSnapshot, LinkClientFailure>, Never>?

    init(endpoint: NWEndpoint, code: String, timeout: TimeInterval,
         continuation: CheckedContinuation<Result<LinkSnapshot, LinkClientFailure>, Never>) {
        conn = NWConnection(to: endpoint, using: .tcp)
        self.code = code
        self.timeout = timeout
        cont = continuation
    }

    func start() {
        conn.stateUpdateHandler = { [self] state in
            switch state {
            case .ready:
                conn.send(content: LinkProtocol.request(code: code), completion: .contentProcessed { [self] _ in receive() })
            case .failed, .waiting:
                finish(.failure(.unreachable))
            default: break
            }
        }
        conn.start(queue: queue)
        queue.asyncAfter(deadline: .now() + timeout) { [self] in finish(.failure(.unreachable)) }
    }

    private func receive() {
        conn.receive(minimumIncompleteLength: 1, maximumLength: 1 << 20) { [self] data, _, isComplete, error in
            if let data { buffer.append(data) }
            guard isComplete || error != nil else { receive(); return }
            if buffer.isEmpty { finish(.failure(.unreachable)); return }
            switch LinkProtocol.decodeReply(buffer) {
            case .success(let s): finish(.success(s))
            case .failure(.wrongCode): finish(.failure(.wrongCode))
            case .failure(.locked): finish(.failure(.locked))
            case .failure: finish(.failure(.badReply))
            }
        }
    }

    private func finish(_ result: Result<LinkSnapshot, LinkClientFailure>) {
        conn.cancel()
        let c = cont
        cont = nil
        c?.resume(returning: result)
    }
}

public enum LinkClientFailure: Error, Sendable, Equatable {
    case unreachable, wrongCode, locked, badReply
}
