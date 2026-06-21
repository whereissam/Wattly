import Foundation
import CIOKit
import CSMCKit

/// Swift wrapper around the C SMC interface.
public final class SMCClient: @unchecked Sendable {
    private var conn: io_connect_t = 0
    private let lock = NSLock()

    public init() throws {
        let result = smc_open(&conn)
        guard result == kIOReturnSuccess else {
            throw SMCError.openFailed(result)
        }
    }

    deinit {
        if conn != 0 {
            smc_close(conn)
        }
    }

    /// Read raw value for an SMC key.
    public func readKey(_ key: String) throws -> SMCValue {
        guard key.count == 4 else {
            throw SMCError.invalidKey(key)
        }
        var val = SMCVal_t()
        let result = lock.withLock {
            smc_read_key(conn, key, &val)
        }
        guard result == kIOReturnSuccess else {
            throw SMCError.readFailed(key, result)
        }
        return SMCValue(raw: val)
    }

    /// Write raw bytes to an SMC key. Requires root.
    public func writeKey(_ key: String, bytes: [UInt8]) throws {
        guard key.count == 4 else {
            throw SMCError.invalidKey(key)
        }
        var val = SMCVal_t()
        val.dataSize = UInt32(bytes.count)
        withUnsafeMutablePointer(to: &val.bytes) { ptr in
            let buf = UnsafeMutableRawPointer(ptr).assumingMemoryBound(to: UInt8.self)
            for (i, byte) in bytes.prefix(Int(SMC_MAX_DATA_SIZE)).enumerated() {
                buf[i] = byte
            }
        }
        let result = lock.withLock {
            smc_write_key(conn, key, &val)
        }
        guard result == kIOReturnSuccess else {
            throw SMCError.writeFailed(key, result)
        }
    }

    /// Read a single-byte key as UInt8. Returns nil if the key doesn't exist.
    public func readByte(_ key: String) -> UInt8? {
        guard let val = try? readKey(key), val.dataSize >= 1 else {
            return nil
        }
        return val.bytes[0]
    }

    /// Total number of SMC keys on this machine.
    public func keyCount() throws -> UInt32 {
        var count: UInt32 = 0
        let result = lock.withLock {
            smc_get_key_count(conn, &count)
        }
        guard result == kIOReturnSuccess else {
            throw SMCError.readFailed("#KEY", result)
        }
        return count
    }
}

// MARK: - Supporting types

public struct SMCValue: Sendable {
    public let key: String
    public let dataType: String
    public let dataSize: UInt32
    public let bytes: [UInt8]

    init(raw: SMCVal_t) {
        var rawCopy = raw

        self.key = withUnsafePointer(to: &rawCopy.key) { ptr in
            String(cString: UnsafeRawPointer(ptr).assumingMemoryBound(to: CChar.self))
        }
        self.dataType = withUnsafePointer(to: &rawCopy.dataType) { ptr in
            String(cString: UnsafeRawPointer(ptr).assumingMemoryBound(to: CChar.self))
        }
        self.dataSize = rawCopy.dataSize
        self.bytes = withUnsafePointer(to: &rawCopy.bytes) { ptr in
            let buf = UnsafeRawPointer(ptr).assumingMemoryBound(to: UInt8.self)
            return Array(UnsafeBufferPointer(start: buf, count: Int(rawCopy.dataSize)))
        }
    }
}

public enum SMCError: Error, LocalizedError {
    case openFailed(kern_return_t)
    case invalidKey(String)
    case readFailed(String, kern_return_t)
    case writeFailed(String, kern_return_t)
    case malformedData(key: String, type: String, expected: Int, actual: Int)
    case writeVerificationFailed(key: String, expected: [UInt8], actual: [UInt8])
    case notFound
    case badCommand
    case keySizeMismatch

    public var errorDescription: String? {
        switch self {
        case .openFailed(let code):
            return "Failed to open SMC connection (0x\(String(code, radix: 16)))"
        case .invalidKey(let key):
            return "Invalid SMC key '\(key)' — must be exactly 4 characters"
        case .readFailed(let key, let code):
            return "Failed to read SMC key '\(key)' (0x\(String(code, radix: 16)))"
        case .writeFailed(let key, let code):
            return "Failed to write SMC key '\(key)' (0x\(String(code, radix: 16)))"
        case .malformedData(let key, let type, let expected, let actual):
            return "SMC key \(key) type \(type) expected \(expected) bytes, got \(actual)"
        case .writeVerificationFailed(let key, let expected, let actual):
            let expectedHex = expected.map { String(format: "%02x", $0) }.joined()
            let actualHex = actual.map { String(format: "%02x", $0) }.joined()
            return "SMC write verification failed for \(key): expected \(expectedHex), read back \(actualHex)"
        case .notFound:
            return "SMC key was not found"
        case .badCommand:
            return "SMC returned a bad command result"
        case .keySizeMismatch:
            return "SMC returned a key size mismatch"
        }
    }
}
