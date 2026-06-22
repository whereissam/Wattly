import Foundation
import AppKit

/// Monitors system sleep/wake transitions.
/// Pauses charge control on sleep, re-applies on wake.
public final class SleepWakeHandler: @unchecked Sendable {

    public typealias WakeHandler = @Sendable () -> Void
    public typealias SleepHandler = @Sendable () -> Void

    private var onWake: WakeHandler?
    private var onSleep: SleepHandler?
    private var observers: [NSObjectProtocol] = []

    public init() {}

    deinit {
        stop()
    }

    /// Start observing sleep/wake notifications.
    public func start(onSleep: @escaping SleepHandler, onWake: @escaping WakeHandler) {
        stop()

        self.onSleep = onSleep
        self.onWake = onWake

        let center = NSWorkspace.shared.notificationCenter

        let sleepObserver = center.addObserver(
            forName: NSWorkspace.willSleepNotification,
            object: nil, queue: .main
        ) { [weak self] _ in
            self?.onSleep?()
        }

        let wakeObserver = center.addObserver(
            forName: NSWorkspace.didWakeNotification,
            object: nil, queue: .main
        ) { [weak self] _ in
            self?.onWake?()
        }

        observers = [sleepObserver, wakeObserver]
    }

    /// Stop observing.
    public func stop() {
        let center = NSWorkspace.shared.notificationCenter
        for observer in observers {
            center.removeObserver(observer)
        }
        observers = []
        onWake = nil
        onSleep = nil
    }
}
