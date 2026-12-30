// SMC backend protocols + verified-write logic.
// Ported from smctl (https://github.com/leaperone/smctl), MIT License.
// Copyright (c) leaperone. See THIRD_PARTY_NOTICES.md.

import Foundation

public struct SMCKeyInfo: Codable, Equatable, Sendable {
    public var dataSize: UInt32
    public var dataType: UInt32
    public var dataAttributes: UInt8

    public init(dataSize: UInt32 = 0, dataType: UInt32 = 0, dataAttributes: UInt8 = 0) {
        self.dataSize = dataSize
        self.dataType = dataType
        self.dataAttributes = dataAttributes
    }

    public var dataTypeString: String {
        FourCharCode.string(dataType)
    }
}

public struct SMCReadValue: Codable, Equatable, Sendable {
    public var key: String
    public var info: SMCKeyInfo
    public var bytes: [UInt8]

    public init(key: String, info: SMCKeyInfo, bytes: [UInt8]) {
        self.key = key
        self.info = info
        self.bytes = bytes
    }

    public var decoded: SMCDecodedValue? {
        try? SMCDataDecoder.decode(key: key, bytes: bytes, dataType: info.dataType)
    }
}

public protocol SMCBackend {
    func readKeyInfo(_ key: String) throws -> SMCKeyInfo
    func readValue(_ key: String) throws -> SMCReadValue
}

public protocol SMCWriteBackend: SMCBackend {
    func writeRawValue(_ key: String, bytes: [UInt8]) throws
}

public struct SMCWriteRetryPolicy: Sendable {
    public var maxAttempts: Int
    public var initialBackoffNanoseconds: UInt64
    /// SMC value writes can apply asynchronously: a read immediately after a successful
    /// write can return the OLD value for several hundred milliseconds. Verification
    /// re-reads up to `verifyReads` times with `verifyIntervalNanoseconds` between reads.
    public var verifyReads: Int
    public var verifyIntervalNanoseconds: UInt64
    public var sleep: @Sendable (UInt64) -> Void

    public init(
        maxAttempts: Int = 3,
        initialBackoffNanoseconds: UInt64 = 50_000_000,
        verifyReads: Int = 6,
        verifyIntervalNanoseconds: UInt64 = 200_000_000,
        sleep: @escaping @Sendable (UInt64) -> Void = { nanoseconds in
            Thread.sleep(forTimeInterval: Double(nanoseconds) / 1_000_000_000)
        }
    ) {
        self.maxAttempts = max(1, maxAttempts)
        self.initialBackoffNanoseconds = initialBackoffNanoseconds
        self.verifyReads = max(1, verifyReads)
        self.verifyIntervalNanoseconds = verifyIntervalNanoseconds
        self.sleep = sleep
    }

    public static let `default` = SMCWriteRetryPolicy()
}

public extension SMCWriteBackend {
    func writeKey(
        _ key: String,
        bytes: [UInt8],
        retryPolicy: SMCWriteRetryPolicy = .default
    ) throws {
        let info = try readKeyInfo(key)
        guard bytes.count == Int(info.dataSize) else {
            throw SMCError.malformedData(
                key: key,
                type: info.dataTypeString,
                expected: Int(info.dataSize),
                actual: bytes.count
            )
        }

        var lastError: Error?
        var delay = retryPolicy.initialBackoffNanoseconds
        for attempt in 1...retryPolicy.maxAttempts {
            do {
                try writeRawValue(key, bytes: bytes)
                var actual: [UInt8] = []
                for verifyAttempt in 1...retryPolicy.verifyReads {
                    let readBack = try readValue(key)
                    actual = readBack.bytes
                    if smcWriteVerified(expected: bytes, actual: actual, dataType: info.dataType) {
                        return
                    }
                    if verifyAttempt < retryPolicy.verifyReads {
                        retryPolicy.sleep(retryPolicy.verifyIntervalNanoseconds)
                    }
                }
                lastError = SMCError.writeVerificationFailed(key: key, expected: bytes, actual: actual)
            } catch {
                lastError = error
            }

            if attempt < retryPolicy.maxAttempts, delay > 0 {
                retryPolicy.sleep(delay)
                delay *= 2
            }
        }

        throw lastError ?? SMCError.writeVerificationFailed(key: key, expected: bytes, actual: [])
    }
}

/// Whether a written value read back as the value we wrote.
///
/// SMC float (`flt`) writes are quantized: the firmware clears low mantissa bits, so a
/// read-back of an interpolated fan target differs from the written bytes by a fraction
/// of an RPM. For `flt` keys we compare the decoded floats within a tolerance; every
/// other type must match exactly so a genuinely failed write is never hidden.
public func smcWriteVerified(expected: [UInt8], actual: [UInt8], dataType: UInt32) -> Bool {
    let actualPrefix = Array(actual.prefix(expected.count))
    if actualPrefix == expected {
        return true
    }
    let types = FourCharCode.normalizedStrings(dataType)
    guard types.contains("flt ") || types.contains("flt") else {
        return false
    }
    guard
        let written = (try? SMCDataDecoder.decode(key: "", bytes: expected, dataType: dataType))?.doubleValue,
        let readBack = (try? SMCDataDecoder.decode(key: "", bytes: actualPrefix, dataType: dataType))?.doubleValue
    else {
        return false
    }
    return abs(written - readBack) <= max(1.0, abs(written) * 0.001)
}
