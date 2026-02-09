import Foundation
import BatteryKit

/// Manages the charge limit by monitoring power events and toggling
/// charging inhibition via the privileged helper.
///
/// Architecture:
/// - PowerSourceMonitor fires events on AC/battery/charge transitions
/// - ChargeLimitController evaluates whether to inhibit or resume charging
/// - HelperClient sends the command to the helper daemon via XPC
/// - SleepWakeHandler pauses/resumes on sleep/wake transitions
///
/// Hysteresis: stops charging at `limit`, resumes at `limit - buffer`.
/// Example: limit=80, buffer=2 → stop at 80%, resume at 78%.
public final class ChargeLimitController: @unchecked Sendable {

    /// Current state of the controller
    public enum State: Sendable {
        case disabled
        case monitoring
        case paused   // paused during sleep
    }

    // MARK: - Configuration

    /// Charge limit percentage (20-100). Set to 100 to effectively disable.
    public var limitPercent: Int {
        get { _limitPercent }
        set {
            lock.lock()
            _limitPercent = max(20, min(100, newValue))
            lock.unlock()
            evaluateNow()
        }
    }

    /// Hysteresis buffer in percentage points.
    /// Charging resumes at (limitPercent - buffer).
    public var hysteresisBuffer: Int = 2

    /// Hard floor: never allow discharge below this percentage.
    public var hardFloor: Int = 20

    /// Callback for state changes (for UI updates).
    public var onStateChange: (@Sendable (ChargeControlState) -> Void)?

    // MARK: - Internal State

    private var _limitPercent: Int = 100
    private var _state: State = .disabled
    private var _inhibitActive = false
    private let lock = NSLock()

    private let monitor = PowerSourceMonitor()
    private let sleepWake = SleepWakeHandler()
    private let helperClient: HelperClient
    private let reader = BatteryReader()

    /// Periodic check timer (runs while charging + limit active)
    private var checkTimer: DispatchSourceTimer?
    private let checkInterval: TimeInterval = 30.0

    public init(helperClient: HelperClient) {
        self.helperClient = helperClient
    }

    deinit {
        stop()
    }

    // MARK: - Public API

    /// Start charge limit monitoring.
    public func start() {
        lock.lock()
        _state = .monitoring
        lock.unlock()

        monitor.start { [weak self] event, status in
            self?.handlePowerEvent(event, status: status)
        }

        sleepWake.start(
            onSleep: { [weak self] in self?.handleSleep() },
            onWake: { [weak self] in self?.handleWake() }
        )

        startPeriodicCheck()
        publishState()
    }

    /// Stop charge limit monitoring and reset charging to default.
    public func stop() {
        stopPeriodicCheck()
        monitor.stop()
        sleepWake.stop()

        lock.lock()
        let wasInhibiting = _inhibitActive
        _state = .disabled
        _inhibitActive = false
        lock.unlock()

        if wasInhibiting {
            Task { try? await helperClient.resetToDefault() }
        }

        publishState()
    }

    /// Force an immediate re-evaluation of the charge limit.
    public func evaluateNow() {
        guard let status = monitor.currentStatus() else { return }
        evaluate(status: status)
    }

    // MARK: - Power Event Handling

    private func handlePowerEvent(_ event: PowerEvent, status: BatteryStatus) {
        lock.lock()
        let state = _state
        lock.unlock()

        guard state == .monitoring else { return }

        switch event {
        case .acConnected:
            // AC just connected — check if we should inhibit
            evaluate(status: status)
            startPeriodicCheck()

        case .acDisconnected:
            // On battery — ensure charging is not inhibited, stop periodic checks
            stopPeriodicCheck()
            resumeChargingIfNeeded()

        case .batteryLevelChanged:
            evaluate(status: status)

        case .chargingStateChanged:
            evaluate(status: status)
        }
    }

    // MARK: - Core Logic

    private func evaluate(status: BatteryStatus) {
        lock.lock()
        let limit = _limitPercent
        let state = _state
        let currentlyInhibiting = _inhibitActive
        lock.unlock()

        guard state == .monitoring else { return }

        // Limit of 100 = disabled
        guard limit < 100 else {
            if currentlyInhibiting {
                resumeChargingIfNeeded()
            }
            return
        }

        // Only relevant when AC is connected
        guard status.isACConnected else { return }

        let current = status.currentPercent
        let resumeAt = max(limit - hysteresisBuffer, hardFloor)

        if current >= limit && !currentlyInhibiting {
            // At or above limit — inhibit charging
            inhibitCharging()
        } else if current <= resumeAt && currentlyInhibiting {
            // Below resume threshold — allow charging again
            resumeCharging()
        }
    }

    private func inhibitCharging() {
        lock.lock()
        _inhibitActive = true
        lock.unlock()

        Task {
            try? await helperClient.setInhibitCharging(enabled: true)
        }

        publishState()
    }

    private func resumeCharging() {
        lock.lock()
        _inhibitActive = false
        lock.unlock()

        Task {
            try? await helperClient.setInhibitCharging(enabled: false)
        }

        publishState()
    }

    private func resumeChargingIfNeeded() {
        lock.lock()
        let wasInhibiting = _inhibitActive
        _inhibitActive = false
        lock.unlock()

        if wasInhibiting {
            Task {
                try? await helperClient.setInhibitCharging(enabled: false)
            }
        }

        publishState()
    }

    // MARK: - Sleep/Wake

    private func handleSleep() {
        lock.lock()
        let wasMonitoring = (_state == .monitoring)
        _state = .paused
        lock.unlock()

        stopPeriodicCheck()

        // Do NOT write to SMC during sleep transition
        if wasMonitoring {
            publishState()
        }
    }

    private func handleWake() {
        lock.lock()
        _state = .monitoring
        // SMC registers may have been reset during sleep, so we can't trust
        // _inhibitActive. Clear it to force evaluate() to re-apply if needed.
        _inhibitActive = false
        lock.unlock()

        startPeriodicCheck()
        publishState()

        // Adaptive re-verify: macOS often resets CH0C during the first seconds after wake.
        // Step 1: Evaluate immediately
        evaluateNow()

        // Step 2: Re-check after 5s (macOS may overwrite our SMC write)
        DispatchQueue.global(qos: .utility).asyncAfter(deadline: .now() + 5.0) { [weak self] in
            self?.evaluateNow()
        }

        // Step 3: Final verification after 7s to confirm the write stuck
        DispatchQueue.global(qos: .utility).asyncAfter(deadline: .now() + 7.0) { [weak self] in
            self?.evaluateNow()
        }
    }

    // MARK: - Periodic Check

    /// While charging with a limit active, periodically re-check battery level.
    /// This catches cases where IOKit notifications are missed.
    private func startPeriodicCheck() {
        stopPeriodicCheck()

        let timer = DispatchSource.makeTimerSource(queue: .global(qos: .utility))
        timer.schedule(deadline: .now() + checkInterval, repeating: checkInterval)
        timer.setEventHandler { [weak self] in
            self?.evaluateNow()
        }
        timer.resume()
        checkTimer = timer
    }

    private func stopPeriodicCheck() {
        checkTimer?.cancel()
        checkTimer = nil
    }

    // MARK: - State Publishing

    private func publishState() {
        lock.lock()
        let state = ChargeControlState(
            controllerState: _state,
            limitPercent: _limitPercent,
            isInhibiting: _inhibitActive
        )
        lock.unlock()

        onStateChange?(state)
    }
}

// MARK: - Published State

/// Snapshot of the charge controller's current state (for UI consumption).
public struct ChargeControlState: Sendable {
    public let controllerState: ChargeLimitController.State
    public let limitPercent: Int
    public let isInhibiting: Bool

    public var isActive: Bool {
        controllerState == .monitoring && limitPercent < 100
    }

    public var statusDescription: String {
        switch controllerState {
        case .disabled:
            return "Charge control disabled"
        case .paused:
            return "Paused (system sleeping)"
        case .monitoring where limitPercent >= 100:
            return "Monitoring (no limit set)"
        case .monitoring where isInhibiting:
            return "Charging paused at \(limitPercent)%"
        case .monitoring:
            return "Limit set to \(limitPercent)%"
        }
    }
}
