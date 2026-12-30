import Foundation
import ObjectiveC

/// macOS's own charge limit and Optimized Charging state, read and set
/// through the system's PowerUI framework (`PowerUISmartChargeClient`).
///
/// - The limit exists on Macs where macOS reports it supported (macOS 26).
///   It works without the helper and keeps holding when Wattly isn't
///   running, so Wattly mirrors its limit there as a second line of defence.
///   Every write is read back; on any mismatch it is turned off and the
///   SMC path stays in charge.
/// - The Optimized Charging state can be read on macOS 15 too.
///
/// PowerUI is a private framework: it is loaded at run time and every
/// selector is checked before use, so a missing or changed API means
/// "unsupported", never a crash.
public final class SystemChargeLimit: @unchecked Sendable {
    public static let shared = SystemChargeLimit()

    /// The lowest limit macOS accepts.
    public static let minimumLimit = 80
    /// macOS limits move in 5 % steps.
    public static let step = 5

    private let client: NSObject?
    private let lock = NSLock()

    private init() {
        client = Self.makeClient()
    }

    // MARK: - Policy

    /// The system limit to request for Wattly's limit, or nil to leave the
    /// system limit off. Rounded down to a step, so macOS never lets the
    /// battery charge above what the user chose; below the minimum it is
    /// off and the SMC path does the work alone.
    public static func target(forLimit limit: Int, controlEnabled: Bool) -> Int? {
        guard controlEnabled, limit < 100, limit >= minimumLimit else { return nil }
        return limit - limit % step
    }

    // MARK: - Limit

    /// macOS supports its own charge limit on this Mac.
    public var isSupported: Bool {
        guard let client, let f: BoolFn = method(client, "isMCLSupported") else { return false }
        return lock.withLock { f(client, sel("isMCLSupported")) }
    }

    /// The system limit currently set and enabled, or nil when it is off.
    public var currentLimit: Int? {
        guard let client,
              let enabled: UIntErrFn = method(client, "isMCLCurrentlyEnabled:"),
              let get: UInt8ErrFn = method(client, "getMCLLimitWithError:") else { return nil }
        return lock.withLock { () -> Int? in
            var error: NSError?
            guard enabled(client, sel("isMCLCurrentlyEnabled:"), &error) != 0, error == nil else { return nil }
            let value = get(client, sel("getMCLLimitWithError:"), &error)
            guard error == nil, value > 0 else { return nil }
            return Int(value)
        }
    }

    /// Set and enable the system limit. True only once macOS reads back
    /// the same value; otherwise the system limit is turned off again.
    @discardableResult
    public func apply(limit: Int) -> Bool {
        guard isSupported, (Self.minimumLimit...100).contains(limit), let client,
              let set: SetLimitFn = method(client, "setMCLLimit:error:"),
              let enable: BoolErrFn = method(client, "enableMCL:") else { return false }
        if currentLimit == limit { return true }
        let written = lock.withLock { () -> Bool in
            var error: NSError?
            guard set(client, sel("setMCLLimit:error:"), UInt8(limit), &error), error == nil else { return false }
            return enable(client, sel("enableMCL:"), &error) && error == nil
        }
        guard written, currentLimit == limit else {
            disable()
            return false
        }
        return true
    }

    /// Turn the system limit off (back to charging to 100 %).
    public func disable() {
        guard isSupported, let client, let f: BoolErrFn = method(client, "disableMCL:") else { return }
        lock.withLock {
            var error: NSError?
            _ = f(client, sel("disableMCL:"), &error)
        }
    }

    // MARK: - Sync

    private static let ownedKey = "systemChargeLimitSetByWattly"

    /// Make the system limit match `target` (nil: off). Turns it off only
    /// when Wattly set it, never a limit the user chose in System Settings.
    /// Blocking (talks to powerd): call off the main thread.
    public func sync(target: Int?) {
        guard isSupported else { return }
        let defaults = UserDefaults.standard
        if let target {
            if apply(limit: target) {
                defaults.set(target, forKey: Self.ownedKey)
            } else {
                defaults.removeObject(forKey: Self.ownedKey)
            }
        } else if let owned = defaults.object(forKey: Self.ownedKey) as? Int {
            if currentLimit == owned { disable() }
            defaults.removeObject(forKey: Self.ownedKey)
        }
    }

    // MARK: - Optimized Charging

    public struct OptimizedChargingState: Equatable, Sendable {
        /// macOS is holding the battery below full right now (Optimized Charging).
        public let engaged: Bool
        /// The battery is held by the system charge limit right now.
        public let chargeLimited: Bool
    }

    /// What macOS's own charging logic is doing right now, or nil if it
    /// can't be read.
    public var optimizedChargingState: OptimizedChargingState? {
        let name = "isOBCEngaged:isMaxChargeLimited:chargingOverrideAllowed:withError:"
        guard let client, let f: OBCFn = method(client, name) else { return nil }
        return lock.withLock { () -> OptimizedChargingState? in
            var engaged = ObjCBool(false), limited = ObjCBool(false), overridable = ObjCBool(false)
            var error: NSError?
            guard f(client, sel(name), &engaged, &limited, &overridable, &error), error == nil else { return nil }
            return OptimizedChargingState(engaged: engaged.boolValue, chargeLimited: limited.boolValue)
        }
    }

    // MARK: - Runtime plumbing

    private typealias BoolFn = @convention(c) (AnyObject, Selector) -> Bool
    private typealias BoolErrFn = @convention(c) (AnyObject, Selector, UnsafeMutablePointer<NSError?>?) -> Bool
    private typealias UIntErrFn = @convention(c) (AnyObject, Selector, UnsafeMutablePointer<NSError?>?) -> UInt64
    private typealias UInt8ErrFn = @convention(c) (AnyObject, Selector, UnsafeMutablePointer<NSError?>?) -> UInt8
    private typealias SetLimitFn = @convention(c) (AnyObject, Selector, UInt8, UnsafeMutablePointer<NSError?>?) -> Bool
    private typealias OBCFn = @convention(c) (AnyObject, Selector, UnsafeMutablePointer<ObjCBool>,
                                              UnsafeMutablePointer<ObjCBool>, UnsafeMutablePointer<ObjCBool>,
                                              UnsafeMutablePointer<NSError?>?) -> Bool
    private typealias InitFn = @convention(c) (AnyObject, Selector, NSString) -> AnyObject?

    private func sel(_ name: String) -> Selector { NSSelectorFromString(name) }

    private func method<F>(_ object: NSObject, _ name: String) -> F? {
        let s = sel(name)
        guard object.responds(to: s) else { return nil }
        return unsafeBitCast(object.method(for: s), to: F.self)
    }

    private static func makeClient() -> NSObject? {
        let path = "/System/Library/PrivateFrameworks/PowerUI.framework/PowerUI"
        guard dlopen(path, RTLD_LAZY) != nil,
              let cls = NSClassFromString("PowerUISmartChargeClient") as? NSObject.Type else { return nil }
        let initSel = NSSelectorFromString("initWithClientName:")
        guard cls.instancesRespond(to: initSel),
              let instance = cls.perform(NSSelectorFromString("alloc"))?.takeUnretainedValue() as? NSObject else { return nil }
        let initImp = unsafeBitCast(instance.method(for: initSel), to: InitFn.self)
        return initImp(instance, initSel, "Wattly" as NSString) as? NSObject
    }
}
