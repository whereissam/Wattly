import Foundation

/// Wire format between the iPhone app and the Mac.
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

    /// Server side: the bytes to send back for a request.
    public static func reply(to request: Data, expectedCode: String, snapshot: () -> LinkSnapshot?) -> Data {
        guard let code = parseRequest(request) else { return errorData("bad-request") }
        guard codesMatch(code, expectedCode) else { return errorData("wrong-code") }
        guard let snap = snapshot(), let data = try? encoder.encode(snap) else { return errorData("not-ready") }
        return data
    }

    /// Client side: decode a reply.
    public static func decodeReply(_ data: Data) -> Result<LinkSnapshot, ClientError> {
        if let snap = try? decoder.decode(LinkSnapshot.self, from: data) { return .success(snap) }
        if let err = try? decoder.decode(ErrorReply.self, from: data) {
            return .failure(err.error == "wrong-code" ? .wrongCode : .server(err.error))
        }
        return .failure(.badReply)
    }

    static func errorData(_ message: String) -> Data {
        (try? encoder.encode(ErrorReply(error: message))) ?? Data()
    }
}
