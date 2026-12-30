import Foundation

/// Wire format between the iPhone app and the Mac.
///
/// Security model: local network only, opt-in on the Mac, read-only data
/// (battery, charger, USB-C ports). The code and reply are not encrypted and the
/// Mac is identified by its Bonjour name only; see docs/todo.md Step 41 for the
/// planned PAKE + TLS pairing. Guessing the code is rate-limited (`AttemptLimiter`).
///
/// The phone opens a TCP connection to the Mac's Bonjour service and sends one
/// line, `WATTLY1 <pairing code>\n`. The Mac answers with the JSON snapshot, or
/// a one-line JSON error, and closes the connection. A pairing code shown on the
/// Mac keeps other people on the same network from reading it.
public enum LinkProtocol {
    public static let bonjourType = "_wattly._tcp"
    public static let magic = "WATTLY1"
    public static let maxRequestBytes = 128
    public static let codeLength = 6

    public struct ErrorReply: Codable, Sendable, Equatable {
        public var error: String
        public init(error: String) { self.error = error }
    }

    public enum ClientError: Error, Equatable, Sendable {
        case locked
        case wrongCode
        case badReply
        case server(String)
    }

    public static func request(code: String) -> Data {
        Data("\(magic) \(code)\n".utf8)
    }

    /// The pairing code from a request line, or nil when malformed.
    public static func parseRequest(_ data: Data) -> String? {
        guard data.count <= maxRequestBytes,
              let line = String(data: data, encoding: .utf8)?
                .split(whereSeparator: \.isNewline).first else { return nil }
        let parts = line.split(separator: " ")
        guard parts.count == 2, parts[0] == magic else { return nil }
        let code = String(parts[1])
        guard code.count == codeLength, code.allSatisfy(\.isNumber) else { return nil }
        return code
    }

    /// Compares codes without early exit.
    public static func codesMatch(_ a: String, _ b: String) -> Bool {
        let x = Array(a.utf8), y = Array(b.utf8)
        guard x.count == y.count else { return false }
        var diff: UInt8 = 0
        for i in x.indices { diff |= x[i] ^ y[i] }
        return diff == 0
    }

    public static func newCode() -> String {
        String(format: "%06d", Int.random(in: 0...999_999))
    }

    public static let encoder: JSONEncoder = {
        let e = JSONEncoder()
        e.dateEncodingStrategy = .secondsSince1970
        return e
    }()

    public static let decoder: JSONDecoder = {
        let d = JSONDecoder()
        d.dateDecodingStrategy = .secondsSince1970
        return d
    }()

    /// Server side: the bytes to send back for a request. Malformed requests and
    /// wrong codes count against `limiter`; while it is locked nothing is checked.
    public static func reply(to request: Data, expectedCode: String, limiter: inout AttemptLimiter,
                             now: Date = Date(), snapshot: () -> LinkSnapshot?) -> Data {
        if limiter.isLocked(at: now) { return errorData("locked") }
        guard let code = parseRequest(request), codesMatch(code, expectedCode) else {
            limiter.recordFailure(at: now)
            return errorData("wrong-code")
        }
        guard let snap = snapshot(), let data = try? encoder.encode(snap) else { return errorData("not-ready") }
        return data
    }

    /// Client side: decode a reply.
    public static func decodeReply(_ data: Data) -> Result<LinkSnapshot, ClientError> {
        if let snap = try? decoder.decode(LinkSnapshot.self, from: data) { return .success(snap) }
        if let err = try? decoder.decode(ErrorReply.self, from: data) {
            switch err.error {
            case "wrong-code": return .failure(.wrongCode)
            case "locked": return .failure(.locked)
            default: return .failure(.server(err.error))
            }
        }
        return .failure(.badReply)
    }

    static func errorData(_ message: String) -> Data {
        (try? encoder.encode(ErrorReply(error: message))) ?? Data()
    }
}

/// Slows down code guessing. Wrong codes add to a global failure count that
/// fades only with time (one forgiven per `forgiveInterval`); a correct code does
/// NOT reset it, so a guesser cannot hide behind the paired phone's polling.
/// From `freeAttempts` failures on, every request is refused for a lockout that
/// doubles per further failure (capped). Only a new pairing code clears it.
/// Global rather than per address, so rotating source addresses does not help;
/// the cost is that a guesser also locks out the phone for a while.
public struct AttemptLimiter: Sendable, Equatable {
    public static let freeAttempts = 5
    public static let baseLockout: TimeInterval = 5
    public static let maxLockout: TimeInterval = 3600
    public static let forgiveInterval: TimeInterval = 600

    /// Fractional, so decay is smooth.
    public private(set) var failures: Double = 0
    public private(set) var lockedUntil: Date?
    private var updatedAt: Date?

    public init() {}

    public func isLocked(at now: Date) -> Bool {
        lockedUntil.map { now < $0 } ?? false
    }

    public mutating func recordFailure(at now: Date) {
        decay(to: now)
        failures += 1
        guard failures >= Double(Self.freeAttempts) else { return }
        let exponent = (failures - Double(Self.freeAttempts)).rounded(.down)
        lockedUntil = now.addingTimeInterval(min(Self.baseLockout * pow(2, exponent), Self.maxLockout))
    }

    /// Call when the pairing code changes: old guesses are worthless now.
    public mutating func reset() {
        failures = 0
        lockedUntil = nil
        updatedAt = nil
    }

    private mutating func decay(to now: Date) {
        if let t = updatedAt {
            failures = max(0, failures - max(0, now.timeIntervalSince(t)) / Self.forgiveInterval)
        }
        updatedAt = now
    }
}
