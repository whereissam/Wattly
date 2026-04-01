import Foundation

/// User-facing battery mode that maps to underlying charge control settings.
/// Simplifies the 20+ settings into 3 clear modes + Custom for power users.
public enum AidenteMode: String, Codable, Sendable, CaseIterable {
    case protect
    case travel
    case fullPower
    case custom

    /// Human-readable display name.
    public var displayName: String {
        switch self {
        case .protect: return "Protect"
        case .travel: return "Travel"
        case .fullPower: return "Full Power"
        case .custom: return "Custom"
        }
    }

    /// Short description of what the mode does.
    public var subtitle: String {
        switch self {
        case .protect: return "Maximum battery lifespan"
        case .travel: return "Full charge, auto-revert"
        case .fullPower: return "Unrestricted charging"
        case .custom: return "Manual configuration"
        }
    }

    /// SF Symbol icon name.
    public var iconName: String {
        switch self {
        case .protect: return "shield.checkered"
        case .travel: return "airplane"
        case .fullPower: return "bolt.fill"
        case .custom: return "slider.horizontal.3"
        }
    }

    /// The 3 selectable modes (Custom is auto-detected, not user-selectable).
    public static var selectableModes: [AidenteMode] {
        [.protect, .travel, .fullPower]
    }
}

/// Settings snapshot that a mode applies atomically.
public struct ModeSettings: Sendable {
    public let chargeLimit: Int
    public let sailingEnabled: Bool
    public let sailingSpread: Int
    public let heatProtectionEnabled: Bool
    public let heatThresholdCelsius: Double
    public let dischargeEnabled: Bool
    public let experimentalEnabled: Bool

    /// Whether this mode uses a top-up (travel mode charges to 100% then reverts).
    public let usesTopUp: Bool

    public static let protect = ModeSettings(
        chargeLimit: 80,
        sailingEnabled: true,
        sailingSpread: 5,
        heatProtectionEnabled: true,
        heatThresholdCelsius: 35.0,
        dischargeEnabled: true,
        experimentalEnabled: true,
        usesTopUp: false
    )

    public static let travel = ModeSettings(
        chargeLimit: 100,
        sailingEnabled: false,
        sailingSpread: 5,
        heatProtectionEnabled: true,
        heatThresholdCelsius: 35.0,
        dischargeEnabled: false,
        experimentalEnabled: true,
        usesTopUp: true
    )

    public static let fullPower = ModeSettings(
        chargeLimit: 100,
        sailingEnabled: false,
        sailingSpread: 5,
        heatProtectionEnabled: false,
        heatThresholdCelsius: 35.0,
        dischargeEnabled: false,
        experimentalEnabled: true,
        usesTopUp: false
    )

    /// Get the settings for a mode (Custom returns protect defaults).
    public static func settings(for mode: AidenteMode) -> ModeSettings {
        switch mode {
        case .protect: return .protect
        case .travel: return .travel
        case .fullPower: return .fullPower
        case .custom: return .protect
        }
    }
}
