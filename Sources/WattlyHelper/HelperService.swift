import Foundation
import WattlyKit

/// Implementation of the XPC protocol. Runs as root in the helper daemon.
/// All SMC writes go through this class.
final class HelperService: NSObject, WattlyHelperProtocol {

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

    // MARK: - WattlyHelperProtocol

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

    func setForceDischarge(enabled: Bool, reply: @escaping (NSError?) -> Void) {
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
        guard let key = keys.forceDischargeKey else {
            reply(helperError(.smcWriteFailed,
                              "No force discharge key available for \(hardware.chipFamily.rawValue)"))
            return
        }

        let writeValue: UInt8 = enabled ? keys.forceDischargeOnByte : 0x00
        do {
            let oldValue = smc.readByte(key)
            try smc.writeKey(key, bytes: [writeValue])
            recordWrite()
            AuditLog.shared.log(action: "setForceDischarge", key: key,
                                oldValue: oldValue.map { String(format: "0x%02x", $0) } ?? "?",
                                newValue: String(format: "0x%02x", writeValue))
            reply(nil)
        } catch {
            AuditLog.shared.log(action: "setForceDischarge",
                                result: "error: \(error.localizedDescription)")
            reply(helperError(.smcWriteFailed, error.localizedDescription))
        }
    }

    func setMagSafeLED(value: UInt8, reply: @escaping (NSError?) -> Void) {
        guard hardware.support != .unsupported else {
            reply(helperError(.unsupportedHardware,
                              "Hardware '\(hardware.modelIdentifier)' is not supported"))
            return
        }

        guard let smc = smcClient else {
            reply(helperError(.smcWriteFailed, "SMC connection not available"))
            return
        }

        let keys = hardware.smcKeys
        guard let key = keys.magSafeLEDKey else {
            reply(helperError(.smcWriteFailed,
                              "MagSafe LED control not available for \(hardware.chipFamily.rawValue)"))
            return
        }

        // Validate: only 0x01 (auto), 0x03 (green), 0x04 (orange) allowed
        guard [0x01, 0x03, 0x04].contains(value) else {
            reply(helperError(.invalidArgument, "Invalid LED value: \(value). Use 1=auto, 3=green, 4=orange"))
            return
        }

        if let rateLimitError = checkRateLimit() {
            reply(rateLimitError)
            return
        }

        do {
            let oldValue = smc.readByte(key)
            try smc.writeKey(key, bytes: [value])
            recordWrite()
            AuditLog.shared.log(action: "setMagSafeLED", key: key,
                                oldValue: oldValue.map { String(format: "0x%02x", $0) } ?? "?",
                                newValue: String(format: "0x%02x", value))
            reply(nil)
        } catch {
            AuditLog.shared.log(action: "setMagSafeLED",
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

        if let key = keys.magSafeLEDKey {
            do {
                try smc.writeKey(key, bytes: [0x01])  // 0x01 = auto (macOS default)
                AuditLog.shared.log(action: "resetToDefault", key: key, newValue: "0x01")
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

    func getAuditLog(count: Int, reply: @escaping (Data?, NSError?) -> Void) {
        let entries = AuditLog.shared.readEntries(count: max(1, min(count, 1000)))
        do {
            let data = try JSONEncoder().encode(entries)
            reply(data, nil)
        } catch {
            reply(nil, helperError(.smcReadFailed, "Failed to encode audit log: \(error.localizedDescription)"))
        }
    }

    func readSMCKeyValues(reply: @escaping (Data?, NSError?) -> Void) {
        guard let smc = smcClient else {
            reply(nil, helperError(.smcReadFailed, "SMC connection not available"))
            return
        }

        var result: [String: String] = [:]

        // Standard probe keys
        let probeKeys = ["BCLM", "CH0B", "CH0C", "CH0I", "CHTE", "CHIE", "BSFC", "B0FC", "B0St"]

        // Keys from detected hardware
        let keys = hardware.smcKeys
        var allKeys = Set(probeKeys)
        if let k = keys.chargeLimitKey { allKeys.insert(k) }
        if let k = keys.inhibitChargingKey { allKeys.insert(k) }
        if let k = keys.inhibitChargingFallbackKey { allKeys.insert(k) }
        if let k = keys.forceDischargeKey { allKeys.insert(k) }
        if let k = keys.magSafeLEDKey { allKeys.insert(k) }

        for key in allKeys.sorted() {
            if let val = try? smc.readKey(key) {
                let hex = val.bytes.map { String(format: "%02x", $0) }.joined(separator: " ")
                result[key] = "\(val.dataType) [\(val.dataSize)]: \(hex)"
            } else {
                result[key] = "(not readable)"
            }
        }

        do {
            let data = try JSONEncoder().encode(result)
            reply(data, nil)
        } catch {
            reply(nil, helperError(.smcReadFailed, "Failed to encode SMC values: \(error.localizedDescription)"))
        }
    }

    func getHelperDiagnostics(reply: @escaping (Data?, NSError?) -> Void) {
        var info: [String: String] = [:]
        info["lastShutdown"] = ShutdownTracker.shared.statusDescription
        info["protocolVersion"] = "\(kWattlyHelperProtocolVersion)"
        info["chipFamily"] = hardware.chipFamily.rawValue
        info["support"] = hardware.support.rawValue
        info["model"] = hardware.modelIdentifier
        info["uptime"] = String(format: "%.0f", ProcessInfo.processInfo.systemUptime)
        info["smcAvailable"] = smcClient != nil ? "true" : "false"

        do {
            let data = try JSONEncoder().encode(info)
            reply(data, nil)
        } catch {
            reply(nil, helperError(.smcReadFailed, "Failed to encode diagnostics: \(error.localizedDescription)"))
        }
    }

    func prepareForUninstall(reply: @escaping (NSError?) -> Void) {
        // Reset charging keys first
        resetToDefault { (error: NSError?) in
            if let error = error {
                reply(error)
                return
            }
            // Delete audit log directory
            let logDir = AuditLog.shared.directoryURL
            try? FileManager.default.removeItem(at: logDir)
            reply(nil)
        }
    }

    func heartbeat(reply: @escaping (NSError?) -> Void) {
        Watchdog.shared.receivedHeartbeat()
        reply(nil)
    }

    func readSMCKey(key: String, reply: @escaping (UInt8, NSError?) -> Void) {
        guard let smc = smcClient else {
            reply(0, helperError(.smcReadFailed, "SMC connection not available"))
            return
        }

        if let value = smc.readByte(key) {
            reply(value, nil)
        } else {
            reply(0, helperError(.smcReadFailed, "Failed to read SMC key '\(key)'"))
        }
    }

    func getVersion(reply: @escaping (Int, String, NSError?) -> Void) {
        let version = kWattlyHelperProtocolVersion
        let build = "\(hardware.chipFamily.rawValue)/\(hardware.support.rawValue)"
        reply(version, build, nil)
    }

    func getSessionInfo(reply: @escaping (Data?, NSError?) -> Void) {
        HelperDelegate.sessionLock.lock()
        let info: [String: String] = [
            "activeSessionID": "\(HelperDelegate.activeSessionID)",
            "activePID": "\(HelperDelegate.activePID)",
            "connectionCount": "\(HelperDelegate.connectionCount)",
        ]
        HelperDelegate.sessionLock.unlock()

        do {
            let data = try JSONEncoder().encode(info)
            reply(data, nil)
        } catch {
            reply(nil, helperError(.smcReadFailed,
                                   "Failed to encode session info: \(error.localizedDescription)"))
        }
    }

    func getFanInfo(reply: @escaping (Data?, NSError?) -> Void) {
        let snapshot = FanLoopController.shared.snapshot()
        do {
            let data = try JSONEncoder().encode(snapshot)
            reply(data, nil)
        } catch {
            reply(nil, helperError(.smcReadFailed, "Failed to encode fan info: \(error.localizedDescription)"))
        }
    }

    func scheduleChargeResume(timestamp: Double, reply: @escaping (NSError?) -> Void) {
        do {
            try ChargeResumeScheduler.shared.schedule(
                at: timestamp > 0 ? Date(timeIntervalSince1970: timestamp) : nil)
            reply(nil)
        } catch {
            reply(error as NSError)
        }
    }

    func setFanPolicy(policyJSON: Data, reply: @escaping (NSError?) -> Void) {
        guard FanLoopController.shared.hasControllableFans else {
            reply(helperError(.unsupportedHardware, "This Mac has no controllable fans."))
            return
        }
        let policy: FanControlPolicy
        do {
            policy = try JSONDecoder().decode(FanControlPolicy.self, from: policyJSON)
        } catch {
            reply(helperError(.invalidArgument, "Invalid fan policy: \(error.localizedDescription)"))
            return
        }
        do {
            try FanLoopController.shared.setPolicy(policy)
            AuditLog.shared.log(action: "setFanPolicy", key: policy.label, result: "ok")
            reply(nil)
        } catch {
            AuditLog.shared.log(action: "setFanPolicy", result: "error: \(error)")
            reply(helperError(.smcWriteFailed, "\(error)"))
        }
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
