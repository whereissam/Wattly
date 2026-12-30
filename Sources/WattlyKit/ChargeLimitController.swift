import Foundation
import BatteryKit
import CIOKit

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
///
/// Sailing Mode: float in a range instead of hard stop/resume.
/// Example: limit=80, spread=5 → stop at 80%, resume at 75%.
///
/// Heat Protection: inhibit charging when temperature is too high,
/// regardless of battery percentage.
public final class ChargeLimitController: @unchecked Sendable {

    /// Current state of the controller
    public enum State: Sendable {
        case disabled
        case monitoring
        case paused   // paused during sleep
    }

    /// Reason for the last inhibit/resume action
    public enum InhibitReason: String, Sendable {
        case limitReached
        case belowResume
        case sailingUpperReached
        case sailingLowerReached
        case heatProtection
        case heatProtectionCleared
        case calibration
        case activeDischarge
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

    // MARK: - Sailing Mode

    /// Whether sailing mode is enabled. When on, the battery floats in a range
    /// instead of using the normal hysteresis buffer.
    public var sailingModeEnabled: Bool {
        get { lock.lock(); defer { lock.unlock() }; return _sailingModeEnabled }
        set {
            lock.lock()
            _sailingModeEnabled = newValue
            lock.unlock()
            evaluateNow()
        }
    }

    /// The spread below the limit for sailing mode (e.g., 5 → limit=80, resume=75).
    public var sailingSpread: Int = 5

    // MARK: - Discharge Control

    /// Whether automatic discharge is enabled. When on, force-drains the battery
    /// to the charge limit using CH0I while AC is connected.
    public var dischargeEnabled: Bool {
        get { lock.lock(); defer { lock.unlock() }; return _dischargeEnabled }
        set {
            lock.lock()
            _dischargeEnabled = newValue
            lock.unlock()
            evaluateNow()
        }
    }

    // MARK: - Sleep & Quit Behavior

    /// When enabled, inhibit charging preemptively when the Mac goes to sleep.
    /// Prevents overnight charging to 100%.
    public var inhibitChargingOnSleep: Bool = false

    /// When enabled, acquire an IOPMAssertion to prevent system idle sleep
    /// while charging toward the limit. Released when limit reached or after 4h.
    public var preventSleepUntilLimit: Bool {
        get { lock.lock(); defer { lock.unlock() }; return _preventSleepUntilLimit }
        set {
            lock.lock()
            _preventSleepUntilLimit = newValue
            lock.unlock()
            evaluateNow()
        }
    }

    // MARK: - MagSafe LED

    /// When enabled, control MagSafe LED color to reflect charging state.
    /// Green when limit reached, orange when charging toward limit, auto when disabled.
    public var magSafeLEDEnabled: Bool = false

    /// MagSafe LED SMC key values
    private static let ledAuto: UInt8 = 0x01
    private static let ledGreen: UInt8 = 0x03
    private static let ledOrange: UInt8 = 0x04

    // MARK: - Heat Protection

    /// Whether heat protection is enabled.
    public var heatProtectionEnabled: Bool {
        get { lock.lock(); defer { lock.unlock() }; return _heatProtectionEnabled }
        set {
            lock.lock()
            _heatProtectionEnabled = newValue
            lock.unlock()
            evaluateNow()
        }
    }

    /// Temperature threshold in Celsius at which to inhibit charging.
    public var heatThresholdCelsius: Double = 35.0

    /// Hysteresis delta: charging resumes when temp drops below (threshold - delta).
    public var heatResumeDeltaCelsius: Double = 2.0

    /// Callback invoked when heat protection activates or deactivates.
    public var onHeatProtectionChange: (@Sendable (Bool) -> Void)?

    /// Callback invoked when control has been degraded for >10 minutes.
    public var onDegradedTooLong: (@Sendable () -> Void)?

    // MARK: - Internal State

    private var _limitPercent: Int = 100
    private var _state: State = .disabled
    private var _inhibitActive = false
    private var _dischargeEnabled = false
    private var _dischargeActive = false
    /// A discharge start is waiting on the helper (see startDischarge).
    private var _dischargePending = false
    private var _preventSleepUntilLimit = false
    private var _lastLEDValue: UInt8 = 0x01  // Track to avoid redundant writes
    private var _sailingModeEnabled = false
    private var _heatProtectionEnabled = false
    private var _heatProtectionActive = false
    private var _lastInhibitReason: InhibitReason?
    private var _skipResetOnStop = false
    /// Charging was blocked only because the Mac went to sleep.
    private var _sleepInhibited = false
    private let lock = NSLock()

    private let monitor = PowerSourceMonitor()
    private let sleepWake = SleepWakeHandler()
    private let helperClient: HelperClient
    private let reader = BatteryReader()
    private let verifier: WriteVerifier
    private let hardwareInfo: HardwareInfo

    /// IOPMAssertion for preventing sleep while charging toward limit
    private var sleepAssertionID: IOPMAssertionID = 0
    private var hasSleepAssertion = false
    private var sleepAssertionTimer: DispatchSourceTimer?
    private let sleepAssertionMaxDuration: TimeInterval = 4 * 3600 // 4 hours

    /// Periodic check timer (runs while charging + limit active)
    private var checkTimer: DispatchSourceTimer?
    private let checkInterval: TimeInterval = 30.0

    public init(helperClient: HelperClient, hardwareInfo: HardwareInfo) {
        self.helperClient = helperClient
        self.hardwareInfo = hardwareInfo
        self.verifier = WriteVerifier(helperClient: helperClient)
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

        verifier.onConfidenceChange = { [weak self] _ in
            self?.publishState()
        }
        verifier.onDegradedTooLong = { [weak self] in
            self?.onDegradedTooLong?()
        }

        // Read what a previous run left in the SMC (the helper keeps the
        // limit across restarts). A leftover discharge is then known, so
        // evaluate() stops it at the limit even though the Mac reports no
        // adapter while it runs. Clearing it blindly here cost a write slot
        // (one per 5 s) and delayed re-applying the limit after a relaunch.
        Task {
            await self.reconcileWithSMC()
            self.evaluateNow()
        }

        monitor.start { [weak self] event, status in
            self?.handlePowerEvent(event, status: status)
        }

        sleepWake.start(
            onSleep: { [weak self] done in
                guard let self else { return done() }
                self.handleSleep(done: done)
            },
            onWake: { [weak self] in self?.handleWake() }
        )

        startPeriodicCheck()
        publishState()
    }

    /// Stop charge limit monitoring and reset charging to default.
    public func stop() {
        stopPeriodicCheck()
        releaseSleepAssertion()
        monitor.stop()
        sleepWake.stop()
        verifier.stop()

        lock.lock()
        let wasInhibiting = _inhibitActive
        let wasDischarging = _dischargeActive
        let skipReset = _skipResetOnStop
        _state = .disabled
        _inhibitActive = false
        _dischargeActive = false
        _heatProtectionActive = false
        _lastInhibitReason = nil
        _lastLEDValue = Self.ledAuto
        lock.unlock()

        if !skipReset && (wasInhibiting || wasDischarging) {
            Task { try? await helperClient.resetToDefault() }
        }

        publishState()
    }

    /// Force an immediate re-evaluation of the charge limit.
    public func evaluateNow() {
        guard let status = monitor.currentStatus() else { return }
        evaluate(status: status)
    }

    /// Mark this controller to skip resetting SMC state when stopped.
    /// Used when the app wants to terminate while preserving the current
    /// charging inhibition state (persistOnQuit).
    public func skipResetOnStop() {
        lock.lock()
        _skipResetOnStop = true
        lock.unlock()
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
            // Forced discharge makes macOS report the adapter as gone while it
            // is still plugged in. That is our own doing, not an unplug: keep
            // watching so the drain stops at the limit.
            if lock.withLock({ _dischargeActive || _dischargePending }) {
                evaluate(status: status)
                return
            }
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

    func evaluate(status: BatteryStatus) {
        lock.lock()
        let limit = _limitPercent
        let state = _state
        let currentlyInhibiting = _inhibitActive
        let currentlyDischarging = _dischargeActive
        let dischargeOn = _dischargeEnabled
        let heatEnabled = _heatProtectionEnabled
        let sailing = _sailingModeEnabled
        lock.unlock()

        guard state == .monitoring else { return }

        // --- Heat protection takes priority ---
        if heatEnabled {
            let shouldInhibitForHeat = evaluateHeatProtection(status: status)
            if shouldInhibitForHeat {
                if currentlyDischarging { stopDischarge() }
                if !currentlyInhibiting {
                    inhibitCharging(reason: .heatProtection)
                }
                return
            }
        }

        // Limit of 100 = disabled
        guard limit < 100 else {
            if currentlyDischarging { stopDischarge() }
            if currentlyInhibiting {
                resumeChargingIfNeeded()
            }
            return
        }

        // Only relevant when AC is connected
        // While force-discharging, macOS reports no adapter (see handlePowerEvent).
        let adapterPresent = status.isACConnected || currentlyDischarging
        guard adapterPresent else { return }

        let current = status.currentPercent

        if sailing {
            // Sailing mode: float in a range
            let upper = limit
            let lower = max(limit - sailingSpread, hardFloor)

            if current >= upper && !currentlyInhibiting {
                inhibitCharging(reason: .sailingUpperReached)
            } else if current <= lower && currentlyInhibiting {
                if currentlyDischarging { stopDischarge() }
                resumeCharging(reason: .sailingLowerReached)
            }
        } else {
            // Normal hysteresis mode
            let resumeAt = max(limit - hysteresisBuffer, hardFloor)

            if current >= limit && !currentlyInhibiting {
                inhibitCharging(reason: .limitReached)
            } else if current <= resumeAt && currentlyInhibiting {
                if currentlyDischarging { stopDischarge() }
                resumeCharging(reason: .belowResume)
            }
        }

        // --- Active discharge: drain to limit when above it ---
        if dischargeOn && adapterPresent && current > limit && !currentlyDischarging {
            startDischarge()
        } else if currentlyDischarging && current <= limit {
            stopDischarge()
        }

        // --- Sleep prevention assertion ---
        updateSleepAssertion(status: status)

        // --- MagSafe LED ---
        updateMagSafeLED()
    }

    /// Evaluate heat protection. Returns true if charging should be inhibited due to heat.
    private func evaluateHeatProtection(status: BatteryStatus) -> Bool {
        let temp = status.temperature
        let thermalState = ProcessInfo.processInfo.thermalState

        lock.lock()
        let wasActive = _heatProtectionActive
        lock.unlock()

        let thermalDanger = (thermalState == .serious || thermalState == .critical)
        let tempHigh = temp >= heatThresholdCelsius
        let tempSafe = temp <= (heatThresholdCelsius - heatResumeDeltaCelsius)
        let thermalSafe = (thermalState == .nominal || thermalState == .fair)

        let shouldActivate = (tempHigh || thermalDanger) && !wasActive
        let shouldDeactivate = wasActive && tempSafe && thermalSafe

        if shouldActivate {
            lock.lock()
            _heatProtectionActive = true
            lock.unlock()
            onHeatProtectionChange?(true)
            return true
        } else if shouldDeactivate {
            lock.lock()
            _heatProtectionActive = false
            _lastInhibitReason = .heatProtectionCleared
            lock.unlock()
            onHeatProtectionChange?(false)
            return false
        }

        return wasActive
    }

    // Enforcement state (`_inhibitActive`, `_dischargeActive`) is set only
    // after the helper confirms the write. Setting it up front made the UI
    // say "Limit Reached" / "Discharging to 80%" with no helper installed,
    // when nothing was being enforced.

    private func inhibitCharging(reason: InhibitReason = .limitReached) {
        let keys = hardwareInfo.smcKeys
        let verifyKey = keys.inhibitChargingKey ?? keys.inhibitChargingFallbackKey
        Task {
            guard await Self.retryingRateLimit({ try await self.helperClient.setInhibitCharging(enabled: true) }) else { return }
            lock.withLock {
                _inhibitActive = true
                _lastInhibitReason = reason
            }
            if let key = verifyKey {
                verifier.scheduleVerification(key: key, expectedValue: 0x01)
            }
            publishState()
        }
    }

    private func resumeCharging(reason: InhibitReason = .belowResume) {
        let keys = hardwareInfo.smcKeys
        let verifyKey = keys.inhibitChargingKey ?? keys.inhibitChargingFallbackKey
        Task {
            guard await Self.retryingRateLimit({ try await self.helperClient.setInhibitCharging(enabled: false) }) else { return }
            lock.withLock {
                _inhibitActive = false
                _lastInhibitReason = reason
            }
            if let key = verifyKey {
                verifier.scheduleVerification(key: key, expectedValue: 0x00)
            }
            publishState()
        }
    }

    private func resumeChargingIfNeeded() {
        lock.lock()
        let wasInhibiting = _inhibitActive
        let wasDischarging = _dischargeActive
        _inhibitActive = false
        _dischargeActive = false
        _heatProtectionActive = false
        lock.unlock()

        if wasDischarging {
            Task { await Self.retryingRateLimit { try await self.helperClient.setForceDischarge(enabled: false) } }
        }
        if wasInhibiting {
            Task {
                await Self.retryingRateLimit { try await self.helperClient.setInhibitCharging(enabled: false) }
            }
        }

        publishState()
    }

    private func startDischarge() {
        // One attempt at a time: evaluate() runs on every battery update, and
        // overlapping attempts kept colliding with the helper's 5 s write limit.
        let (alreadyInhibited, inFlight) = lock.withLock { () -> (Bool, Bool) in
            let busy = _dischargePending
            _dischargePending = true
            return (_inhibitActive, busy)
        }
        guard !inFlight else { return }

        Task {
            defer { lock.withLock { _dischargePending = false } }
            if !alreadyInhibited {
                guard await Self.retryingRateLimit({ try await self.helperClient.setInhibitCharging(enabled: true) }) else { return }
            }
            // Back-to-back with the inhibit write, so it usually hits the
            // helper's one-write-per-5s limit; it was always rejected before.
            let discharging = await Self.retryingRateLimit { try await self.helperClient.setForceDischarge(enabled: true) }
            lock.withLock {
                _inhibitActive = true
                _dischargeActive = discharging
                if discharging { _lastInhibitReason = .activeDischarge }
            }
            publishState()
        }
    }

    /// The helper accepts one SMC write every 5 s. Two writes in a row (inhibit,
    /// then discharge) made the second fail silently. Retry once the window passes.
    @discardableResult
    static func retryingRateLimit(attempts: Int = 3, delayNanos: UInt64 = 5_500_000_000,
                                  _ write: () async throws -> Void) async -> Bool {
        for attempt in 0..<attempts {
            do {
                try await write()
                return true
            } catch {
                guard attempt < attempts - 1 else { return false }
                try? await Task.sleep(nanoseconds: delayNanos)
            }
        }
        return false
    }

    private func stopDischarge() {
        lock.lock()
        let wasDischarging = _dischargeActive
        _dischargeActive = false
        lock.unlock()

        if wasDischarging {
            Task { await Self.retryingRateLimit { try await self.helperClient.setForceDischarge(enabled: false) } }
        }

        publishState()
    }

    // MARK: - Sleep Assertion

    private func acquireSleepAssertion() {
        lock.lock()
        guard !hasSleepAssertion else {
            lock.unlock()
            return
        }
        let result = IOPMAssertionCreateWithName(
            kIOPMAssertionTypePreventUserIdleSystemSleep as CFString,
            IOPMAssertionLevel(kIOPMAssertionLevelOn),
            "Wattly: charging toward limit" as CFString,
            &sleepAssertionID
        )
        hasSleepAssertion = (result == kIOReturnSuccess)

        if hasSleepAssertion {
            // Safety timeout: auto-release after 4 hours
            let timer = DispatchSource.makeTimerSource(queue: .global(qos: .utility))
            timer.schedule(deadline: .now() + sleepAssertionMaxDuration)
            timer.setEventHandler { [weak self] in
                self?.releaseSleepAssertion()
            }
            timer.resume()
            sleepAssertionTimer = timer
        }
        lock.unlock()

        publishState()
    }

    private func releaseSleepAssertion() {
        lock.lock()
        sleepAssertionTimer?.cancel()
        sleepAssertionTimer = nil
        guard hasSleepAssertion else {
            lock.unlock()
            return
        }
        IOPMAssertionRelease(sleepAssertionID)
        hasSleepAssertion = false
        lock.unlock()

        publishState()
    }

    /// Update sleep assertion based on current charging state.
    private func updateSleepAssertion(status: BatteryStatus) {
        lock.lock()
        let shouldPrevent = _preventSleepUntilLimit && _limitPercent < 100
        let limit = _limitPercent
        let currentlyHasAssertion = hasSleepAssertion
        lock.unlock()

        guard shouldPrevent else {
            releaseSleepAssertion()
            return
        }

        // Acquire when: AC connected, charging, and below limit
        let needsAssertion = status.isACConnected
            && status.isCharging
            && status.currentPercent < limit

        if needsAssertion && !currentlyHasAssertion {
            acquireSleepAssertion()
        } else if !needsAssertion && currentlyHasAssertion {
            releaseSleepAssertion()
        }
    }

    // MARK: - MagSafe LED Control

    private func updateMagSafeLED() {
        guard magSafeLEDEnabled, hardwareInfo.smcKeys.magSafeLEDKey != nil else {
            // Reset to auto if feature was just disabled
            lock.lock()
            let needsReset = _lastLEDValue != Self.ledAuto
            if needsReset { _lastLEDValue = Self.ledAuto }
            lock.unlock()
            if needsReset {
                Task { try? await helperClient.setMagSafeLED(value: Self.ledAuto) }
            }
            return
        }

        lock.lock()
        let inhibiting = _inhibitActive
        let limit = _limitPercent
        let lastValue = _lastLEDValue

        let desiredValue: UInt8
        if limit >= 100 {
            desiredValue = Self.ledAuto
        } else if inhibiting {
            desiredValue = Self.ledGreen
        } else {
            desiredValue = Self.ledOrange
        }

        guard desiredValue != lastValue else {
            lock.unlock()
            return
        }
        _lastLEDValue = desiredValue
        lock.unlock()

        Task { try? await helperClient.setMagSafeLED(value: desiredValue) }
    }

    // MARK: - Sleep/Wake

    /// `done` lets the Mac sleep; it is called once "stop charging" has
    /// reached the SMC, so the write can't be cut off by the sleep.
    private func handleSleep(done: @escaping @Sendable () -> Void) {
        lock.lock()
        let wasMonitoring = (_state == .monitoring)
        let shouldInhibitOnSleep = inhibitChargingOnSleep && _limitPercent < 100 && !_inhibitActive
        _state = .paused
        _sleepInhibited = false
        lock.unlock()

        stopPeriodicCheck()
        releaseSleepAssertion()

        if wasMonitoring {
            publishState()
        }

        guard shouldInhibitOnSleep && wasMonitoring else { return done() }
        Task {
            // One quick retry only: the system waits for us.
            let ok = await Self.retryingRateLimit(attempts: 2, delayNanos: 2_000_000_000) {
                try await self.helperClient.setInhibitCharging(enabled: true)
            }
            lock.withLock { _sleepInhibited = ok }
            done()
        }
    }

    private func handleWake() {
        let wasSleepInhibited = lock.withLock { () -> Bool in
            guard _state == .paused else { return false }
            _state = .monitoring
            let v = _sleepInhibited
            _sleepInhibited = false
            return v
        }

        startPeriodicCheck()
        publishState()

        // The SMC may have changed while asleep: read it rather than guess.
        // Charging we paused only for the sleep is resumed here; evaluate()
        // blocks it again if the battery is at the limit.
        Task {
            if wasSleepInhibited {
                if await Self.retryingRateLimit({ try await self.helperClient.setInhibitCharging(enabled: false) }) {
                    lock.withLock { _inhibitActive = false }
                }
            }
            await self.reconcileWithSMC()
            self.evaluateNow()
        }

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
            guard let self else { return }
            Task {
                await self.reconcileWithSMC()
                self.evaluateNow()
            }
        }
        timer.resume()
        checkTimer = timer
    }

    /// Take the charging keys' real state from the SMC instead of trusting
    /// what we last wrote. Runs at start and on every 30 s check.
    /// - The helper may have cleared them (update, reinstall, crash), and the
    ///   cached "inhibiting" flag then let the Mac charge to 100%.
    /// - The limit now survives an app restart (the helper keeps it), so a
    ///   fresh start must know charging is already blocked, or it never
    ///   resumes at the lower bound.
    func reconcileWithSMC() async {
        let keys = hardwareInfo.smcKeys
        var smcInhibit: Bool?
        var smcDischarge: Bool?
        if let key = keys.inhibitChargingKey ?? keys.inhibitChargingFallbackKey,
           let value = try? await helperClient.readSMCKey(key) {
            smcInhibit = value != 0
        }
        if let key = keys.forceDischargeKey,
           let value = try? await helperClient.readSMCKey(key) {
            smcDischarge = value != 0
        }
        let changed = lock.withLock { () -> Bool in
            // A write in flight is about to change the keys; don't race it.
            guard !_dischargePending else { return false }
            var changed = false
            if let smcInhibit, smcInhibit != _inhibitActive { _inhibitActive = smcInhibit; changed = true }
            if let smcDischarge, smcDischarge != _dischargeActive { _dischargeActive = smcDischarge; changed = true }
            return changed
        }
        if changed { publishState() }
    }

    private func stopPeriodicCheck() {
        checkTimer?.cancel()
        checkTimer = nil
    }

    // MARK: - State Publishing

    private func publishState() {
        lock.lock()
        let sailing = _sailingModeEnabled
        let limit = _limitPercent
        let spread = sailingSpread
        let floor = hardFloor
        let preventingSleep = hasSleepAssertion
        let state = ChargeControlState(
            controllerState: _state,
            limitPercent: limit,
            isInhibiting: _inhibitActive,
            isDischarging: _dischargeActive,
            isPreventingSleep: preventingSleep,
            sailingModeEnabled: sailing,
            sailingUpperLimit: limit,
            sailingLowerLimit: max(limit - spread, floor),
            isHeatProtectionActive: _heatProtectionActive,
            lastInhibitReason: _lastInhibitReason,
            confidence: verifier.confidence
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
    public let isDischarging: Bool
    public let isPreventingSleep: Bool
    public let sailingModeEnabled: Bool
    public let sailingUpperLimit: Int
    public let sailingLowerLimit: Int
    public let isHeatProtectionActive: Bool
    public let lastInhibitReason: ChargeLimitController.InhibitReason?
    public let confidence: ControlConfidence
    /// Human-readable reasons explaining the current state (populated by ReasonEngine at the UI layer).
    public var reasons: [ChargeReason]

    public init(
        controllerState: ChargeLimitController.State,
        limitPercent: Int,
        isInhibiting: Bool,
        isDischarging: Bool = false,
        isPreventingSleep: Bool = false,
        sailingModeEnabled: Bool = false,
        sailingUpperLimit: Int = 0,
        sailingLowerLimit: Int = 0,
        isHeatProtectionActive: Bool = false,
        lastInhibitReason: ChargeLimitController.InhibitReason? = nil,
        confidence: ControlConfidence = .full,
        reasons: [ChargeReason] = []
    ) {
        self.controllerState = controllerState
        self.limitPercent = limitPercent
        self.isInhibiting = isInhibiting
        self.isDischarging = isDischarging
        self.isPreventingSleep = isPreventingSleep
        self.sailingModeEnabled = sailingModeEnabled
        self.sailingUpperLimit = sailingUpperLimit
        self.sailingLowerLimit = sailingLowerLimit
        self.isHeatProtectionActive = isHeatProtectionActive
        self.lastInhibitReason = lastInhibitReason
        self.confidence = confidence
        self.reasons = reasons
    }

    public var isActive: Bool {
        controllerState == .monitoring && limitPercent < 100
    }

    public var statusDescription: String {
        switch controllerState {
        case .disabled:
            return String(localized: "Charge control disabled")
        case .paused:
            return String(localized: "Paused (system sleeping)")
        case .monitoring where isHeatProtectionActive:
            return String(localized: "Charging paused (heat protection)")
        case .monitoring where limitPercent >= 100:
            return String(localized: "Monitoring (no limit set)")
        case .monitoring where isDischarging:
            return String(localized: "Discharging to \(limitPercent)%")
        case .monitoring where isInhibiting && sailingModeEnabled:
            return String(localized: "Sailing at \(sailingUpperLimit)% (range \(sailingLowerLimit)–\(sailingUpperLimit)%)")
        case .monitoring where isInhibiting:
            return String(localized: "Charging paused at \(limitPercent)%")
        case .monitoring where sailingModeEnabled:
            return String(localized: "Sailing mode (\(sailingLowerLimit)–\(sailingUpperLimit)%)")
        case .monitoring:
            return String(localized: "Limit set to \(limitPercent)%")
        }
    }
}
