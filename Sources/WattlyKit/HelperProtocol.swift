import Foundation

// MARK: - XPC Protocol (shared between app and helper)

/// The Mach service name used for XPC communication.
public let kWattlyHelperMachServiceName = BundleIDs.helper

/// Current helper protocol version. App and helper must agree on this.
/// v7: added fan control (getFanInfo / setFanPolicy).
/// v9: fan loop no longer rewrites F0Md on Apple Silicon, repeated errors
///     logged once; bumped so installed v8 helpers are offered an update.
/// v10: scheduleChargeResume, so a top-up can start while the Mac sleeps.
/// v11: the watchdog ignores time asleep, so charging no longer resumes overnight.
/// v12: the limit stays set when the app or helper goes away;
///      only a forced discharge is stopped. Normal charging returns after a day
///      awake without the app.
public let kWattlyHelperProtocolVersion: Int = 12

/// XPC protocol exposed by the privileged helper daemon.
/// Both the app (client) and helper (server) must see this definition.
@objc public protocol WattlyHelperProtocol {
    /// Read current battery status as JSON-encoded Data.
    func getStatus(reply: @escaping (Data?, NSError?) -> Void)

    /// Set the charge limit percentage (20-100).
    func setChargeLimit(percent: Int, reply: @escaping (NSError?) -> Void)

    /// Enable or disable charging inhibition while AC is connected.
    func setInhibitCharging(enabled: Bool, reply: @escaping (NSError?) -> Void)

    /// Enable or disable force discharge (CH0I) while AC is connected.
    func setForceDischarge(enabled: Bool, reply: @escaping (NSError?) -> Void)

    /// Set MagSafe LED color. Values: 1=auto, 3=green, 4=orange.
    func setMagSafeLED(value: UInt8, reply: @escaping (NSError?) -> Void)

    /// Reset all charging controls to factory default.
    func resetToDefault(reply: @escaping (NSError?) -> Void)

    /// Heartbeat from the app. Helper uses this to detect app crashes.
    /// If no heartbeat received within the timeout, helper resets charging.
    func heartbeat(reply: @escaping (NSError?) -> Void)

    /// Get helper version info. Used by app to detect version mismatch.
    func getVersion(reply: @escaping (Int, String, NSError?) -> Void)

    /// Read the last N audit log entries as JSON-encoded [String].
    func getAuditLog(count: Int, reply: @escaping (Data?, NSError?) -> Void)

    /// Read all detectable SMC key values as JSON-encoded [String: String].
    func readSMCKeyValues(reply: @escaping (Data?, NSError?) -> Void)

    /// Reset charging keys to default and delete audit logs. Call before uninstall.
    func prepareForUninstall(reply: @escaping (NSError?) -> Void)

    /// Get helper diagnostics info as JSON-encoded [String: String].
    /// Includes shutdown status, uptime, etc.
    func getHelperDiagnostics(reply: @escaping (Data?, NSError?) -> Void)

    /// Read a single SMC key value (first byte).
    func readSMCKey(key: String, reply: @escaping (UInt8, NSError?) -> Void)

    /// Get session info (active session ID, connection count) as JSON.
    func getSessionInfo(reply: @escaping (Data?, NSError?) -> Void)

    /// Read fan capabilities, current fan status, temperatures, and safety/guard state
    /// as a JSON-encoded `FanInfoSnapshot`.
    func getFanInfo(reply: @escaping (Data?, NSError?) -> Void)

    /// Set the fan control policy (JSON-encoded `FanControlPolicy`): auto, manual RPM,
    /// or a temp→RPM curve. The helper's always-on loop enforces it under the thermal guard.
    func setFanPolicy(policyJSON: Data, reply: @escaping (NSError?) -> Void)

    /// Wake the Mac at `timestamp` (seconds since 1970) and allow charging
    /// then, even if it is asleep. 0 cancels. At most 24 hours ahead. (v10)
    func scheduleChargeResume(timestamp: Double, reply: @escaping (NSError?) -> Void)
}

// MARK: - XPC Error Domain

public let kWattlyHelperErrorDomain = BundleIDs.helper + ".error"

public enum HelperErrorCode: Int {
    case unsupportedHardware = 1
    case smcReadFailed = 2
    case smcWriteFailed = 3
    case invalidArgument = 4
    case rateLimited = 5
    case versionMismatch = 6
}

/// Create an NSError for XPC transport (NSError is required by @objc protocols).
public func helperError(_ code: HelperErrorCode, _ message: String) -> NSError {
    NSError(domain: kWattlyHelperErrorDomain, code: code.rawValue,
            userInfo: [NSLocalizedDescriptionKey: message])
}
