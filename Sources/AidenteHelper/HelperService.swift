import Foundation
import AidenteKit

/// Implementation of the XPC protocol. Runs as root in the helper daemon.
/// All SMC writes go through this class.
final class HelperService: NSObject, AidenteHelperProtocol {

    private let reader = BatteryReader()
    private let detector = HardwareDetector()
    private let hardware: HardwareInfo
    private let smcClient: SMCClient?

    /// Global rate limiting: shared across all connections so multiple
    /// clients cannot bypass the write interval by opening separate connections.
    private static let minWriteInterval: TimeInterval = 5.0
    nonisolated(unsafe) private static var lastWriteTime: Date = .distantPast
    private static let writeLock = NSLock()

    override init() {
        self.hardware = detector.detect()
        self.smcClient = try? SMCClient()

        super.init()

        if smcClient == nil {
            AuditLog.shared.log(action: "init", result: "smc_open_failed")
        } else {
            AuditLog.shared.log(action: "init",
                                key: "model=\(hardware.modelIdentifier)",
                                result: "ok (\(hardware.chipFamily.rawValue), \(hardware.support.rawValue))")
        }
    }

    // MARK: - AidenteHelperProtocol

    func getStatus(reply: @escaping (Data?, NSError?) -> Void) {
        do {
            let status = try reader.readStatus()
            let data = try JSONEncoder().encode(status)
            reply(data, nil)
        } catch {
            AuditLog.shared.log(action: "getStatus", result: "error: \(error.localizedDescription)")
            reply(nil, helperError(.smcReadFailed, error.localizedDescription))
        }
    }

    func setChargeLimit(percent: Int, reply: @escaping (NSError?) -> Void) {
        guard (20...100).contains(percent) else {
            reply(helperError(.invalidArgument, "Charge limit must be 20-100, got \(percent)"))
            return
        }

        guard hardware.support != .unsupported else {
            reply(helperError(.unsupportedHardware,
                              "Hardware '\(hardware.modelIdentifier)' is not supported"))
            return
        }

        guard let smc = smcClient else {
            reply(helperError(.smcWriteFailed, "SMC connection not available"))
            return
        }

        if let rateLimitError = checkRateLimit() {
            reply(rateLimitError)
            return
        }

        let keys = hardware.smcKeys
        do {
            if let key = keys.chargeLimitKey {
                // Intel: write BCLM directly
                let adjusted = UInt8(max(percent - 3, 20))
                let oldValue = smc.readByte(key)
                try smc.writeKey(key, bytes: [adjusted])
                recordWrite()
                AuditLog.shared.log(action: "setChargeLimit", key: key,
                                    oldValue: oldValue.map { "\($0)" } ?? "?",
                                    newValue: "\(adjusted)")
            } else {
                // Apple Silicon: no hardware charge limit key, use inhibit toggle
                // This will be managed by the charge limit controller (Step 2)
                reply(helperError(.smcWriteFailed,
                                  "Apple Silicon requires active charge control — use setInhibitCharging"))
                return
            }
            reply(nil)
        } catch {
            AuditLog.shared.log(action: "setChargeLimit", result: "error: \(error.localizedDescription)")
            reply(helperError(.smcWriteFailed, error.localizedDescription))
        }
    }

    func setInhibitCharging(enabled: Bool, reply: @escaping (NSError?) -> Void) {
        guard hardware.support != .unsupported else {
            reply(helperError(.unsupportedHardware,
                              "Hardware '\(hardware.modelIdentifier)' is not supported"))
            return
        }

        guard let smc = smcClient else {
            reply(helperError(.smcWriteFailed, "SMC connection not available"))
            return
        }

        if let rateLimitError = checkRateLimit() {
            reply(rateLimitError)
            return
        }

        let keys = hardware.smcKeys
        guard let key = keys.inhibitChargingKey ?? keys.inhibitChargingFallbackKey else {
            reply(helperError(.smcWriteFailed,
                              "No inhibit charging key available for \(hardware.chipFamily.rawValue)"))
            return
        }

        let writeValue: UInt8 = enabled ? 0x01 : 0x00
        do {
            let oldValue = smc.readByte(key)
            try smc.writeKey(key, bytes: [writeValue])
            recordWrite()
            AuditLog.shared.log(action: "setInhibitCharging", key: key,
                                oldValue: oldValue.map { String(format: "0x%02x", $0) } ?? "?",
                                newValue: String(format: "0x%02x", writeValue))
            reply(nil)
        } catch {
            AuditLog.shared.log(action: "setInhibitCharging",
                                result: "error: \(error.localizedDescription)")
            reply(helperError(.smcWriteFailed, error.localizedDescription))
        }
    }

    func resetToDefault(reply: @escaping (NSError?) -> Void) {
        guard let smc = smcClient else {
            reply(helperError(.smcWriteFailed, "SMC connection not available"))
            return
        }

        let keys = hardware.smcKeys
        var errors: [String] = []

        if let key = keys.chargeLimitKey {
            do {
                try smc.writeKey(key, bytes: [100])
                AuditLog.shared.log(action: "resetToDefault", key: key, newValue: "100")
            } catch {
                errors.append("\(key): \(error.localizedDescription)")
            }
        }

        if let key = keys.inhibitChargingKey {
            do {
                try smc.writeKey(key, bytes: [0x00])
                AuditLog.shared.log(action: "resetToDefault", key: key, newValue: "0x00")
            } catch {
                errors.append("\(key): \(error.localizedDescription)")
            }
        }

        if let key = keys.forceDischargeKey {
            do {
                try smc.writeKey(key, bytes: [0x00])
                AuditLog.shared.log(action: "resetToDefault", key: key, newValue: "0x00")
            } catch {
                errors.append("\(key): \(error.localizedDescription)")
            }
        }

        recordWrite()

        if errors.isEmpty {
            AuditLog.shared.log(action: "resetToDefault", result: "ok")
            reply(nil)
        } else {
            let msg = "Partial reset failure: " + errors.joined(separator: "; ")
            AuditLog.shared.log(action: "resetToDefault", result: "partial: \(msg)")
            reply(helperError(.smcWriteFailed, msg))
        }
    }

    func heartbeat(reply: @escaping (NSError?) -> Void) {
        Watchdog.shared.receivedHeartbeat()
        reply(nil)
    }

    func getVersion(reply: @escaping (Int, String, NSError?) -> Void) {
        let version = kAidenteHelperProtocolVersion
        let build = "\(hardware.chipFamily.rawValue)/\(hardware.support.rawValue)"
        reply(version, build, nil)
    }

    // MARK: - Rate Limiting

    private func checkRateLimit() -> NSError? {
        Self.writeLock.lock()
        defer { Self.writeLock.unlock() }

        let elapsed = Date().timeIntervalSince(Self.lastWriteTime)
        if elapsed < Self.minWriteInterval {
            let wait = Self.minWriteInterval - elapsed
            AuditLog.shared.log(action: "rate_limited",
                                result: "retry in \(String(format: "%.1f", wait))s")
            return helperError(.rateLimited,
                               "Rate limited — wait \(String(format: "%.1f", wait))s between writes")
        }
        return nil
    }

    private func recordWrite() {
        Self.writeLock.lock()
        Self.lastWriteTime = Date()
        Self.writeLock.unlock()
    }
}
