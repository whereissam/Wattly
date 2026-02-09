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
/// Uses `IOPSNotificationCreateRunLoopSource` for high-level power events and
/// `IOServiceAddInterestNotification` on `AppleSmartBattery` for low-level
/// property changes (temperature, voltage, raw capacity).
public final class PowerSourceMonitor: @unchecked Sendable {

    /// Callback invoked on every power source change.
    public typealias EventHandler = @Sendable (PowerEvent, BatteryStatus) -> Void

    private var runLoopSource: CFRunLoopSource?
    private var retainedSelf: UnsafeMutableRawPointer?
    private var handler: EventHandler?
    private let reader = BatteryReader()

    // IORegistry interest notification state
    private var ioNotificationPort: IONotificationPortRef?
    private var ioNotificationIterator: io_object_t = IO_OBJECT_NULL
    private var retainedSelfForIOService: UnsafeMutableRawPointer?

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

        // Set up IORegistry interest notification on AppleSmartBattery for
        // low-level property changes (temperature, voltage, raw capacity).
        let batteryService = IOServiceGetMatchingService(
            kIOMainPortDefault,
            IOServiceNameMatching("AppleSmartBattery")
        )
        if batteryService != IO_OBJECT_NULL {
            let port = IONotificationPortCreate(kIOMainPortDefault)
            if let port {
                let ioSource = IONotificationPortGetRunLoopSource(port)?.takeUnretainedValue()
                if let ioSource {
                    CFRunLoopAddSource(CFRunLoopGetMain(), ioSource, .defaultMode)
                }

                let ioContext = Unmanaged.passRetained(self).toOpaque()
                self.retainedSelfForIOService = ioContext

                var iterator: io_object_t = IO_OBJECT_NULL
                let kr = IOServiceAddInterestNotification(
                    port,
                    batteryService,
                    kIOGeneralInterest,
                    PowerSourceMonitor.ioServiceCallback,
                    ioContext,
                    &iterator
                )
                if kr == KERN_SUCCESS {
                    self.ioNotificationPort = port
                    self.ioNotificationIterator = iterator
                } else {
                    // Clean up on failure: remove runloop source before destroying port
                    if let ioSource {
                        CFRunLoopRemoveSource(CFRunLoopGetMain(), ioSource, .defaultMode)
                    }
                    IONotificationPortDestroy(port)
                    Unmanaged<PowerSourceMonitor>.fromOpaque(ioContext).release()
                    self.retainedSelfForIOService = nil
                }
            }
            IOObjectRelease(batteryService)
        }

        // Read initial state
        handlePowerSourceChange()
    }

    // C function pointer — IOServiceInterestCallback signature
    private static let ioServiceCallback: IOServiceInterestCallback = { refcon, _, _, _ in
        guard let refcon else { return }
        let monitor = Unmanaged<PowerSourceMonitor>.fromOpaque(refcon).takeUnretainedValue()
        DispatchQueue.main.async {
            monitor.handlePowerSourceChange()
        }
    }

    /// Stop monitoring.
    public func stop() {
        // Tear down IORegistry interest notification
        if let port = ioNotificationPort {
            if let ioSource = IONotificationPortGetRunLoopSource(port)?.takeUnretainedValue() {
                CFRunLoopRemoveSource(CFRunLoopGetMain(), ioSource, .defaultMode)
            }
            IONotificationPortDestroy(port)
            ioNotificationPort = nil
        }
        if ioNotificationIterator != IO_OBJECT_NULL {
            IOObjectRelease(ioNotificationIterator)
            ioNotificationIterator = IO_OBJECT_NULL
        }
        if let context = retainedSelfForIOService {
            Unmanaged<PowerSourceMonitor>.fromOpaque(context).release()
            retainedSelfForIOService = nil
        }

        // Tear down IOPSNotification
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
