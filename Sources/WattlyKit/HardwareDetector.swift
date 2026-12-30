import Foundation
import SMCKit

/// Chip family classification
public enum ChipFamily: String, Sendable, Codable {
    case intel = "Intel"
    case m1 = "Apple M1"
    case m2 = "Apple M2"
    case m3 = "Apple M3"
    case m4 = "Apple M4"
    case unknown = "Unknown"
}

/// Level of hardware support for charge control
public enum HardwareSupport: String, Sendable, Codable {
    /// Full support: can read battery stats and write SMC keys
    case full = "Full"
    /// Partial support: can read stats, write support is experimental
    case partial = "Partial"
    /// Read-only: can read battery stats but cannot control charging
    case readOnly = "Read-Only"
    /// Unsupported: unknown hardware
    case unsupported = "Unsupported"
}

/// SMC keys available for a given chip family
public struct SMCKeySet: Sendable {
    /// Key to set charge limit (Intel: BCLM, Apple Silicon: N/A — use inhibit)
    public let chargeLimitKey: String?
    /// Key to inhibit charging (Apple Silicon: CH0C preferred)
    public let inhibitChargingKey: String?
    /// Fallback inhibit key (Apple Silicon: CH0B)
    public let inhibitChargingFallbackKey: String?
    /// Key to force discharge (Apple Silicon: CH0I, or CHIE on newer firmware)
    public let forceDischargeKey: String?
    /// Byte that turns force discharge on: 0x01 for CH0I, 0x08 for CHIE.
    public var forceDischargeOnByte: UInt8 = 0x01
    /// Key to control MagSafe LED color (Apple Silicon: ACLC)
    /// Values: 0x01 = auto (macOS default), 0x03 = green, 0x04 = orange
    public let magSafeLEDKey: String?
}

/// Hardware information for the current machine.
public struct HardwareInfo: Sendable {
    public let modelIdentifier: String
    public let chipFamily: ChipFamily
    public let support: HardwareSupport
    public let smcKeys: SMCKeySet
    /// Marketing chip name for display, e.g. "Apple M4 Pro". Falls back to the family name.
    public let chipName: String

    public init(
        modelIdentifier: String,
        chipFamily: ChipFamily,
        support: HardwareSupport,
        smcKeys: SMCKeySet,
        chipName: String? = nil
    ) {
        self.modelIdentifier = modelIdentifier
        self.chipFamily = chipFamily
        self.support = support
        self.smcKeys = smcKeys
        self.chipName = chipName ?? chipFamily.rawValue
    }
}

/// Detects the current Mac's hardware and determines support level.
public struct HardwareDetector: Sendable {

    public init() {}

    /// Detect hardware info for the current machine.
    public func detect() -> HardwareInfo {
        let model = readSysctl("hw.model") ?? "Unknown"
        let cpuBrand = readSysctl("machdep.cpu.brand_string") ?? ""
        let chipFamily = Self.classifyChip(cpuBrand: cpuBrand, model: model)
        let support = supportLevel(for: chipFamily)
        let keys = smcKeys(for: chipFamily)

        return HardwareInfo(
            modelIdentifier: model,
            chipFamily: chipFamily,
            support: support,
            smcKeys: keys,
            chipName: Self.displayChipName(cpuBrand: cpuBrand, family: chipFamily)
        )
    }

    /// Human-readable chip name: the CPU brand string on Apple Silicon
    /// ("Apple M4 Pro"), otherwise the family name.
    static func displayChipName(cpuBrand: String, family: ChipFamily) -> String {
        let trimmed = cpuBrand.trimmingCharacters(in: .whitespaces)
        if family != .intel, family != .unknown, trimmed.hasPrefix("Apple") {
            return trimmed
        }
        return family.rawValue
    }

    // MARK: - Private

    static func classifyChip(cpuBrand: String, model: String) -> ChipFamily {
        // Apple Silicon brand strings look like "Apple M4 Pro".
        if cpuBrand.contains("Apple") {
            if let gen = appleSiliconGeneration(cpuBrand) {
                switch gen {
                case 1: return .m1
                case 2: return .m2
                case 3: return .m3
                // M4 and anything newer: treat as the newest known family, whose
                // support is "partial" (experimental), rather than claiming full
                // support for unverified hardware.
                default: return .m4
                }
            }
            // Apple Silicon without a recognisable generation: be cautious.
            return .m4
        }

        // Intel
        if cpuBrand.contains("Intel") { return .intel }

        // Fallback: check model identifier patterns
        // Mac14,x = M2, Mac15,x = M3, Mac16,x = M4, etc.
        if let macNum = Self.extractMacModelNumber(model) {
            if macNum >= 16 { return .m4 }
            if macNum >= 15 { return .m3 }
            if macNum >= 14 { return .m2 }
            if macNum >= 13 { return .m1 }
            return .intel
        }

        return .unknown
    }

    /// Extract N from "Apple MN…" (e.g. "Apple M4 Pro" → 4, "Apple M10" → 10).
    static func appleSiliconGeneration(_ brand: String) -> Int? {
        guard let range = brand.range(of: #"\bM(\d+)\b"#, options: .regularExpression) else { return nil }
        return Int(brand[range].dropFirst())
    }

    private func supportLevel(for chip: ChipFamily) -> HardwareSupport {
        switch chip {
        case .intel: return .full
        case .m1, .m2, .m3: return .full
        case .m4: return .partial  // Experimental due to Tahoe firmware issues
        case .unknown: return .unsupported
        }
    }

    private func smcKeys(for chip: ChipFamily) -> SMCKeySet {
        switch chip {
        case .intel:
            return SMCKeySet(
                chargeLimitKey: "BCLM",
                inhibitChargingKey: nil,
                inhibitChargingFallbackKey: nil,
                forceDischargeKey: nil,
                magSafeLEDKey: nil
            )
        case .m1, .m2, .m3, .m4:
            // Newer SMC firmware (seen on M4 / macOS 15.7+) drops CH0B/CH0C/CH0I
            // and uses CHTE (ui32: 0 = charge, 1 = inhibit) and CHIE
            // (0x00 = normal, 0x08 = force discharge). Probe instead of guessing
            // from the model: the same Mac changes keys with a firmware update.
            if usesTahoeChargeKeys() {
                var keys = SMCKeySet(
                    chargeLimitKey: nil,
                    inhibitChargingKey: "CHTE",
                    inhibitChargingFallbackKey: nil,
                    forceDischargeKey: "CHIE",
                    magSafeLEDKey: "ACLC"
                )
                keys.forceDischargeOnByte = 0x08
                return keys
            }
            return SMCKeySet(
                chargeLimitKey: nil,  // No hardware charge limit on AS
                inhibitChargingKey: "CH0C",
                inhibitChargingFallbackKey: "CH0B",
                forceDischargeKey: "CH0I",
                magSafeLEDKey: "ACLC"  // MagSafe LED control
            )
        case .unknown:
            return SMCKeySet(
                chargeLimitKey: nil,
                inhibitChargingKey: nil,
                inhibitChargingFallbackKey: nil,
                forceDischargeKey: nil,
                magSafeLEDKey: nil
            )
        }
    }

    /// True when the SMC has CHTE but not the older CH0C key. Reading is
    /// allowed without root, so the app and the helper reach the same answer.
    private func usesTahoeChargeKeys() -> Bool {
        guard let smc = try? SMCClient() else { return false }
        let hasLegacy = (try? smc.readKey("CH0C")) != nil || (try? smc.readKey("CH0B")) != nil
        let hasTahoe = (try? smc.readKey("CHTE")) != nil
        return hasTahoe && !hasLegacy
    }

    private func readSysctl(_ name: String) -> String? {
        var size = 0
        sysctlbyname(name, nil, &size, nil, 0)
        guard size > 0 else { return nil }

        var buffer = [UInt8](repeating: 0, count: size)
        sysctlbyname(name, &buffer, &size, nil, 0)
        // Drop trailing null bytes
        let trimmed = buffer.prefix(while: { $0 != 0 })
        return String(decoding: trimmed, as: UTF8.self)
    }

    private static func extractMacModelNumber(_ model: String) -> Int? {
        // "Mac14,7" → 14, "MacBookPro18,1" → 18
        guard let regex = try? NSRegularExpression(
            pattern: "(?:MacBookPro|MacBookAir|MacBook|Macmini|iMac|Mac)(\\d+),",
            options: []
        ) else { return nil }

        let range = NSRange(model.startIndex..., in: model)
        guard let match = regex.firstMatch(in: model, range: range),
              let numRange = Range(match.range(at: 1), in: model) else {
            return nil
        }
        return Int(model[numRange])
    }
}
