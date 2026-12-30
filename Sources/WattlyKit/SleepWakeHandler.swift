import Foundation
import IOKit
import IOKit.pwr_mgt

/// Monitors system sleep/wake transitions through IORegisterForSystemPower.
///
/// Unlike NSWorkspace's willSleep notification, this lets us hold the sleep
/// until the charge-control write has reached the SMC: the system waits for
/// IOAllowPowerChange (we give it at most `maxSleepDelay`). With NSWorkspace
/// the Mac could fall asleep before "stop charging" was written and charge
/// all night.
public final class SleepWakeHandler: @unchecked Sendable {

    public typealias WakeHandler = @Sendable () -> Void
    /// Called before sleep; call `done` once it is safe to sleep.
    public typealias SleepHandler = @Sendable (_ done: @escaping @Sendable () -> Void) -> Void

    /// Longest we hold a sleep (the system forces it after 30 s anyway).
    public var maxSleepDelay: TimeInterval = 8

    private var onWake: WakeHandler?
    private var onSleep: SleepHandler?
    private var rootPort: io_connect_t = 0
    private var notifier: io_object_t = 0
    private var notifyPort: IONotificationPortRef?
    private let queue = DispatchQueue(label: "tw.wattly.sleepwake")

    public init() {}

    deinit {
        stop()
    }

    /// Start observing sleep/wake.
    public func start(onSleep: @escaping SleepHandler, onWake: @escaping WakeHandler) {
        stop()
        self.onSleep = onSleep
        self.onWake = onWake

        let context = Unmanaged.passUnretained(self).toOpaque()
        rootPort = IORegisterForSystemPower(context, &notifyPort, { context, _, messageType, argument in
            guard let context else { return }
            let handler = Unmanaged<SleepWakeHandler>.fromOpaque(context).takeUnretainedValue()
            handler.handle(messageType: messageType, argument: argument)
        }, &notifier)

        guard rootPort != 0, let notifyPort else { return }
        IONotificationPortSetDispatchQueue(notifyPort, queue)
    }

    /// Stop observing.
    public func stop() {
        if notifier != 0 {
            IODeregisterForSystemPower(&notifier)
            notifier = 0
        }
        if rootPort != 0 {
            IOServiceClose(rootPort)
            rootPort = 0
        }
        if let notifyPort {
            IONotificationPortDestroy(notifyPort)
            self.notifyPort = nil
        }
        onWake = nil
        onSleep = nil
    }

    private func handle(messageType: natural_t, argument: UnsafeMutableRawPointer?) {
        let token = Int(bitPattern: argument)
        switch messageType {
        case IOMessage.canSystemSleep:
            // Idle sleep request: never veto it.
            IOAllowPowerChange(rootPort, token)
        case IOMessage.systemWillSleep:
            allowAfterSleepHandler(token: token)
        case IOMessage.systemHasPoweredOn:
            onWake?()
        default:
            break
        }
    }

    private func allowAfterSleepHandler(token: Int) {
        let port = rootPort
        let once = OnceFlag()
        let allow: @Sendable () -> Void = {
            guard once.take() else { return }
            IOAllowPowerChange(port, token)
        }
        queue.asyncAfter(deadline: .now() + maxSleepDelay, execute: allow)
        if let onSleep {
            onSleep(allow)
        } else {
            allow()
        }
    }
}

/// IOKit's kIOMessage* power values are C macros Swift doesn't import:
/// iokit_common_msg(x) = 0xE0000000 | x (IOMessage.h).
private enum IOMessage {
    static let canSystemSleep: natural_t = 0xE000_0270
    static let systemWillSleep: natural_t = 0xE000_0280
    static let systemHasPoweredOn: natural_t = 0xE000_0300
}

/// True for the first caller only.
private final class OnceFlag: @unchecked Sendable {
    private var taken = false
    private let lock = NSLock()
    func take() -> Bool {
        lock.lock(); defer { lock.unlock() }
        if taken { return false }
        taken = true
        return true
    }
}
