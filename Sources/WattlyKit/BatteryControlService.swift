import Foundation
import BatteryKit
import SMCKit

/// Protocol for battery charge control operations.
public protocol BatteryControlService: Sendable {
    /// Read current battery status.
    func getStatus() async throws -> BatteryStatus
    /// Set the charge limit percentage (20-100).
    func setChargeLimit(percent: Int) async throws
    /// Enable or disable charging inhibition while AC is connected.
    func setInhibitCharging(enabled: Bool) async throws
    /// Reset all charging controls to default (normal charging).
    func resetToDefault() async throws
}

// MARK: - Dry-Run Implementation

/// Logs intended SMC writes without actually touching hardware.
/// Used for testing and "what would happen" simulation.
public final class DryRunBatteryControlService: BatteryControlService {
    private let reader = BatteryReader()
    private let hardware: HardwareInfo

    public init(hardware: HardwareInfo) {
        self.hardware = hardware
    }

    public func getStatus() async throws -> BatteryStatus {
        try reader.readStatus()
    }

    public func setChargeLimit(percent: Int) async throws {
        guard (20...100).contains(percent) else {
            throw ControlError.invalidPercent(percent)
        }
        let keys = hardware.smcKeys
        if let key = keys.chargeLimitKey {
            // Intel path: would write BCLM
            let adjustedPercent = max(percent - 3, 20) // Account for overshoot
            log("[DRY RUN] Would write SMC key '\(key)' = \(adjustedPercent) (requested \(percent)%)")
        } else if let key = keys.inhibitChargingKey {
            // Apple Silicon path: would toggle charging
            log("[DRY RUN] Would use active toggle via '\(key)' to maintain \(percent)% limit")
        } else {
            log("[DRY RUN] No charge limit key available for \(hardware.chipFamily.rawValue)")
        }
    }

    public func setInhibitCharging(enabled: Bool) async throws {
        let keys = hardware.smcKeys
        if let key = keys.inhibitChargingKey {
            let value: UInt8 = enabled ? 0x01 : 0x00
            log("[DRY RUN] Would write SMC key '\(key)' = 0x\(String(value, radix: 16)) (inhibit=\(enabled))")
        } else {
            log("[DRY RUN] No inhibit charging key available for \(hardware.chipFamily.rawValue)")
        }
    }

    public func resetToDefault() async throws {
        let keys = hardware.smcKeys
        if let key = keys.chargeLimitKey {
            log("[DRY RUN] Would write SMC key '\(key)' = 100 (reset to default)")
        }
        if let key = keys.inhibitChargingKey {
            log("[DRY RUN] Would write SMC key '\(key)' = 0x00 (enable charging)")
        }
        if let key = keys.forceDischargeKey {
            log("[DRY RUN] Would write SMC key '\(key)' = 0x00 (disable force discharge)")
        }
        log("[DRY RUN] Reset to default complete")
    }

    private func log(_ message: String) {
        print(message)
    }
}

// MARK: - Live Implementation (stub — requires privileged helper)

/// Performs actual SMC writes. Requires root privileges.
/// In production this will proxy through the XPC helper daemon.
public final class LiveBatteryControlService: BatteryControlService {
    private let reader = BatteryReader()
    private let smcClient: SMCClient
    private let hardware: HardwareInfo

    public init(smcClient: SMCClient, hardware: HardwareInfo) {
        self.smcClient = smcClient
        self.hardware = hardware
    }

    public func getStatus() async throws -> BatteryStatus {
        try reader.readStatus()
    }

    public func setChargeLimit(percent: Int) async throws {
        guard (20...100).contains(percent) else {
            throw ControlError.invalidPercent(percent)
        }
        guard hardware.support != .unsupported else {
            throw ControlError.unsupportedHardware(hardware.modelIdentifier)
        }

        let keys = hardware.smcKeys
        if let key = keys.chargeLimitKey {
            // Intel: write BCLM directly
            let adjusted = UInt8(max(percent - 3, 20))
            try smcClient.writeKey(key, bytes: [adjusted])
        } else {
            // Apple Silicon: will be handled by charge limit controller
            // which toggles inhibit charging based on current percentage
            throw ControlError.requiresActiveControl
        }
    }

    public func setInhibitCharging(enabled: Bool) async throws {
        guard hardware.support != .unsupported else {
            throw ControlError.unsupportedHardware(hardware.modelIdentifier)
        }

        let keys = hardware.smcKeys
        guard let key = keys.inhibitChargingKey else {
            throw ControlError.keyNotAvailable("inhibit charging")
        }

        let value: UInt8 = enabled ? 0x01 : 0x00
        try smcClient.writeKey(key, bytes: [value])
    }

    public func resetToDefault() async throws {
        let keys = hardware.smcKeys

        if let key = keys.chargeLimitKey {
            try smcClient.writeKey(key, bytes: [100])
        }
        if let key = keys.inhibitChargingKey {
            try smcClient.writeKey(key, bytes: [0x00])
        }
        if let key = keys.forceDischargeKey {
            try smcClient.writeKey(key, bytes: [0x00])
        }
    }
}

// MARK: - Errors

public enum ControlError: Error, LocalizedError {
    case invalidPercent(Int)
    case unsupportedHardware(String)
    case keyNotAvailable(String)
    case requiresActiveControl

    public var errorDescription: String? {
        switch self {
        case .invalidPercent(let p):
            return "Charge limit must be 20-100, got \(p)"
        case .unsupportedHardware(let model):
            return "Hardware '\(model)' is not supported for charge control"
        case .keyNotAvailable(let feature):
            return "SMC key for '\(feature)' is not available on this hardware"
        case .requiresActiveControl:
            return "This hardware requires active charge control (not a single write)"
        }
    }
}
