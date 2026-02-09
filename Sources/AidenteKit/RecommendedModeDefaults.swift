import Foundation

/// Safe default values for "Recommended Battery Care" mode.
public enum RecommendedModeDefaults {
    public static let chargeLimit = 80
    public static let sailingEnabled = true
    public static let sailingSpread = 5
    public static let heatProtectionEnabled = true
    public static let heatThresholdCelsius = 35.0
    public static let hardFloor = 20
}
