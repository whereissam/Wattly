import Foundation
import IOKit
import IOKit.ps

/// Event emitted when power source state changes.
public enum PowerEvent: Sendable {
    /// AC adapter was connected
    case acConnected
    /// AC adapter was disconnected
    case acDisconnected
    /// Charging state changed (started or stopped)
    case chargingStateChanged(isCharging: Bool)
    /// Battery level changed
    case batteryLevelChanged(percent: Int)
}

/// Monitors power source changes using IOKit notifications (no polling).
/// Uses `IOPSNotificationCreateRunLoopSource` for event-driven updates.
public final class PowerSourceMonitor: @unchecked Sendable {

    /// Callback invoked on every power source change.
    public typealias EventHandler = @Sendable (PowerEvent, BatteryStatus) -> Void

    private var runLoopSource: CFRunLoopSource?
    private var retainedSelf: UnsafeMutableRawPointer?
    private var handler: EventHandler?
    private let reader = BatteryReader()

    // Track previous state to detect transitions
    private var previousACConnected: Bool?
    private var previousIsCharging: Bool?
    private var previousPercent: Int?
    private let stateLock = NSLock()

    public init() {}

    deinit {
        stop()
    }

    /// Start monitoring power source changes on the current run loop.
    /// The handler is called on the run loop thread whenever a power event occurs.
    public func start(handler: @escaping EventHandler) {
        stop()

        self.handler = handler

        // Create a bridging context to pass self into the C callback.
        // Store the pointer so we can release the +1 retain in stop().
        let context = Unmanaged.passRetained(self).toOpaque()
        self.retainedSelf = context

        let source = IOPSNotificationCreateRunLoopSource({ context in
            guard let context else { return }
            let monitor = Unmanaged<PowerSourceMonitor>.fromOpaque(context)
                .takeUnretainedValue()
            monitor.handlePowerSourceChange()
        }, context)

        guard let source = source?.takeRetainedValue() else { return }

        self.runLoopSource = source
        CFRunLoopAddSource(CFRunLoopGetMain(), source, .defaultMode)

        // Read initial state
        handlePowerSourceChange()
    }

    /// Stop monitoring.
    public func stop() {
        if let source = runLoopSource {
            CFRunLoopRemoveSource(CFRunLoopGetMain(), source, .defaultMode)
            runLoopSource = nil
        }
        if let context = retainedSelf {
            Unmanaged<PowerSourceMonitor>.fromOpaque(context).release()
            retainedSelf = nil
        }
        handler = nil
    }

    /// Read current battery status (convenience for one-shot reads).
    public func currentStatus() -> BatteryStatus? {
        try? reader.readStatus()
    }

    // MARK: - Private

    private func handlePowerSourceChange() {
        guard let status = try? reader.readStatus() else { return }
        guard let handler = self.handler else { return }

        stateLock.lock()
        let prevAC = previousACConnected
        let prevCharging = previousIsCharging
        let prevPercent = previousPercent

        previousACConnected = status.isACConnected
        previousIsCharging = status.isCharging
        previousPercent = status.currentPercent
        stateLock.unlock()

        // Detect AC transitions
        if let prevAC, prevAC != status.isACConnected {
            if status.isACConnected {
                handler(.acConnected, status)
            } else {
                handler(.acDisconnected, status)
            }
        }

        // Detect charging state transitions
        if let prevCharging, prevCharging != status.isCharging {
            handler(.chargingStateChanged(isCharging: status.isCharging), status)
        }

        // Detect battery level changes
        if let prevPercent, prevPercent != status.currentPercent {
            handler(.batteryLevelChanged(percent: status.currentPercent), status)
        }

        // First read — emit current state
        if prevAC == nil {
            if status.isACConnected {
                handler(.acConnected, status)
            } else {
                handler(.acDisconnected, status)
            }
        }
    }
}
