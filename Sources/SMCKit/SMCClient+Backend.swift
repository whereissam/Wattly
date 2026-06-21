import Foundation

/// Adapts `SMCClient` (raw C/IOKit read/write) to the `SMCWriteBackend` protocol so the
/// ported fan controller and key catalog can drive real hardware. Read failures are
/// surfaced as `SMCError.notFound` so capability probing treats unreadable keys as absent.
extension SMCClient: SMCWriteBackend {
    public func readKeyInfo(_ key: String) throws -> SMCKeyInfo {
        let value = try readOrNotFound(key)
        return Self.keyInfo(from: value)
    }

    public func readValue(_ key: String) throws -> SMCReadValue {
        let value = try readOrNotFound(key)
        return SMCReadValue(key: key, info: Self.keyInfo(from: value), bytes: value.bytes)
    }

    public func writeRawValue(_ key: String, bytes: [UInt8]) throws {
        // Calls SMCClient's own two-argument raw write (the verified `writeKey(_:bytes:
        // retryPolicy:)` lives in the protocol extension and is selected via that signature).
        try writeKey(key, bytes: bytes)
    }

    // MARK: - Private

    private func readOrNotFound(_ key: String) throws -> SMCValue {
        do {
            return try readKey(key)
        } catch {
            throw SMCError.notFound
        }
    }

    private static func keyInfo(from value: SMCValue) -> SMCKeyInfo {
        let typeCode = (try? FourCharCode.make(value.dataType)) ?? 0
        return SMCKeyInfo(dataSize: value.dataSize, dataType: typeCode)
    }
}
