import Foundation
import BatteryKit
import CIOKit

/// Preconditions required before calibration can start.
public struct CalibrationPrecondition: Sendable {
    public let isACConnected: Bool
    public let temperatureOK: Bool
    public let thermalStateOK: Bool
    public let healthOK: Bool

    public var allMet: Bool {
        isACConnected && temperatureOK && thermalStateOK && healthOK
    }

    public var failureReasons: [String] {
        var reasons: [String] = []
        if !isACConnected { reasons.append("AC adapter must be connected") }
        if !temperatureOK { reasons.append("Battery temperature is too high") }
        if !thermalStateOK { reasons.append("System thermal state is too high") }
        if !healthOK { reasons.append("Battery health is too low (< 70%)") }
        return reasons
    }
}

/// Automated battery calibration controller.
///
/// Runs a three-phase cycle to recalibrate the battery gauge:
/// 1. **Charge to 100%** — overrides all limits, charges to full
/// 2. **Discharge to floor** — inhibits charging, keeps Mac awake, drains to target
/// 3. **Recharge to 100%** — charges back to full, then restores user's normal limit
///
/// Persists state to disk so calibration survives app restarts.
public final class CalibrationController: @unchecked Sendable {

    /// Calibration phase
    public enum Phase: String, Codable, Sendable {
        case idle
        case chargingToFull
        case dischargingToFloor
        case rechargingToFull
        case complete
        case cancelled
    }

    /// Snapshot of calibration state (Codable for persistence, Sendable for thread safety)
    public struct CalibrationState: Codable, Sendable {
        public var phase: Phase
        public var startDate: Date
        public var phaseStartDate: Date
        public var percentAtPhaseStart: Int
        public var currentPercent: Int
        public var isCharging: Bool

        /// Computed progress across all phases (0.0 – 1.0)
        public var progress: Double {
            switch phase {
            case .idle, .cancelled:
                return 0
            case .chargingToFull:
                // Phase 1 = 0% to 33%
                let range = max(100 - percentAtPhaseStart, 1)
                let done = max(currentPercent - percentAtPhaseStart, 0)
                return Double(done) / Double(range) * 0.33
            case .dischargingToFloor:
                // Phase 2 = 33% to 66%
                let range = max(percentAtPhaseStart - 10, 1)
                let done = max(percentAtPhaseStart - currentPercent, 0)
                return 0.33 + Double(done) / Double(range) * 0.34
            case .rechargingToFull:
                // Phase 3 = 66% to 100%
                let range = max(100 - percentAtPhaseStart, 1)
                let done = max(currentPercent - percentAtPhaseStart, 0)
                return 0.67 + Double(done) / Double(range) * 0.33
            case .complete:
                return 1.0
            }
        }

        public var phaseDescription: String {
            switch phase {
            case .idle: return "Ready to calibrate"
            case .chargingToFull: return "Phase 1: Charging to 100%"
            case .dischargingToFloor: return "Phase 2: Discharging to 10%"
            case .rechargingToFull: return "Phase 3: Recharging to 100%"
            case .complete: return "Calibration complete"
            case .cancelled: return "Calibration cancelled"
            }
        }

        /// Estimated time remaining in seconds (rough estimate)
        public var estimatedTimeRemaining: TimeInterval? {
            let elapsed = Date().timeIntervalSince(phaseStartDate)
            guard elapsed > 30 else { return nil } // Need some data

            let percentMoved: Int
            switch phase {
            case .chargingToFull, .rechargingToFull:
                percentMoved = max(currentPercent - percentAtPhaseStart, 1)
                let remaining = 100 - currentPercent
                let rate = elapsed / Double(percentMoved)
                return rate * Double(remaining)
            case .dischargingToFloor:
                percentMoved = max(percentAtPhaseStart - currentPercent, 1)
                let remaining = currentPercent - 10
                let rate = elapsed / Double(percentMoved)
                return rate * Double(remaining)
            default:
                return nil
            }
        }
    }

    // MARK: - Configuration

    /// Floor to discharge to during calibration
    public var dischargeFloor: Int = 10

    /// Callback for state updates (for UI)
    public var onStateChange: (@Sendable (CalibrationState) -> Void)?

    /// Callback invoked on phase transitions (for notifications)
    public var onPhaseChange: (@Sendable (Phase) -> Void)?

    /// Callback invoked when calibration is aborted due to unsafe conditions.
    public var onAbort: (@Sendable (String) -> Void)?

    // MARK: - Internal State

    private var _state: CalibrationState
    private let lock = NSLock()
    private let monitor = PowerSourceMonitor()
    private let helperClient: HelperClient
    private var checkTimer: DispatchSourceTimer?
    private let checkInterval: TimeInterval = 30.0

    /// IOPMAssertion to prevent sleep during discharge
    private var sleepAssertionID: IOPMAssertionID = 0
    private var hasSleepAssertion = false

    /// Persistence path
    private static let stateFileURL: URL = {
        let appSupport = try! FileManager.default.url(
            for: .applicationSupportDirectory, in: .userDomainMask,
            appropriateFor: nil, create: true
        )
        let dir = appSupport.appendingPathComponent("Aidente", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir.appendingPathComponent("calibration-state.json")
    }()

    public init(helperClient: HelperClient) {
        self.helperClient = helperClient
        // Try to load persisted state
        if let data = try? Data(contentsOf: Self.stateFileURL),
           let saved = try? JSONDecoder().decode(CalibrationState.self, from: data),
           saved.phase != .idle && saved.phase != .complete && saved.phase != .cancelled {
            _state = saved
        } else {
            _state = CalibrationState(
                phase: .idle,
                startDate: Date(),
                phaseStartDate: Date(),
                percentAtPhaseStart: 0,
                currentPercent: 0,
                isCharging: false
            )
        }
    }

    deinit {
        stopMonitoring()
        releaseSleepAssertion()
    }

    // MARK: - Public API

    /// Current calibration state snapshot
    public var currentState: CalibrationState {
        lock.lock()
        defer { lock.unlock() }
        return _state
    }

    /// Whether calibration is actively running
    public var isActive: Bool {
        lock.lock()
        defer { lock.unlock() }
        let phase = _state.phase
        return phase == .chargingToFull || phase == .dischargingToFloor || phase == .rechargingToFull
    }

    /// Check calibration preconditions against current battery state.
    public func checkPreconditions() -> CalibrationPrecondition {
        let status = PowerSourceMonitor().currentStatus()
        let thermalState = ProcessInfo.processInfo.thermalState
        let health = status?.healthPercent ?? 0
        let temp = status?.temperature ?? 99

        return CalibrationPrecondition(
            isACConnected: status?.isACConnected ?? false,
            temperatureOK: temp < 40,
            thermalStateOK: thermalState == .nominal || thermalState == .fair,
            healthOK: health > 70
        )
    }

    /// Start calibration. Returns non-nil `CalibrationPrecondition` if preconditions fail.
    public func start() -> CalibrationPrecondition? {
        let preconditions = checkPreconditions()
        guard preconditions.allMet else { return preconditions }

        guard let status = PowerSourceMonitor().currentStatus() else { return preconditions }

        lock.lock()
        _state = CalibrationState(
            phase: .chargingToFull,
            startDate: Date(),
            phaseStartDate: Date(),
            percentAtPhaseStart: status.currentPercent,
            currentPercent: status.currentPercent,
            isCharging: status.isCharging
        )
        lock.unlock()

        // Allow charging to 100%
        Task { try? await helperClient.setInhibitCharging(enabled: false) }

        persistState()
        publishState()
        onPhaseChange?(.chargingToFull)

        startMonitoring()
        return nil
    }

    /// Cancel calibration and reset to defaults.
    public func cancel() {
        stopMonitoring()
        releaseSleepAssertion()

        lock.lock()
        _state.phase = .cancelled
        lock.unlock()

        Task { try? await helperClient.resetToDefault() }

        persistState()
        publishState()
        onPhaseChange?(.cancelled)
        clearPersistedState()
    }

    /// Resume a persisted calibration (called on app restart).
    public func resumeIfNeeded() {
        guard isActive else { return }

        // Re-apply phase-specific actions
        lock.lock()
        let phase = _state.phase
        lock.unlock()

        switch phase {
        case .chargingToFull, .rechargingToFull:
            Task { try? await helperClient.setInhibitCharging(enabled: false) }
        case .dischargingToFloor:
            Task { try? await helperClient.setInhibitCharging(enabled: true) }
            acquireSleepAssertion()
        default:
            break
        }

        startMonitoring()
        publishState()
    }

    // MARK: - Evaluation

    private func evaluate(status: BatteryStatus) {
        lock.lock()
        _state.currentPercent = status.currentPercent
        _state.isCharging = status.isCharging
        let phase = _state.phase
        lock.unlock()

        // Continuous safety checks during calibration
        if let abortReason = checkContinuousPreconditions(status: status, phase: phase) {
            abortCalibration(reason: abortReason)
            return
        }

        switch phase {
        case .chargingToFull:
            if status.currentPercent >= 100 {
                transitionTo(.dischargingToFloor, status: status)
            }
        case .dischargingToFloor:
            if status.currentPercent <= dischargeFloor {
                transitionTo(.rechargingToFull, status: status)
            }
        case .rechargingToFull:
            if status.currentPercent >= 100 {
                transitionTo(.complete, status: status)
            }
        default:
            break
        }

        persistState()
        publishState()
    }

    private func checkContinuousPreconditions(status: BatteryStatus, phase: Phase) -> String? {
        // AC must stay connected during charge phases
        if (phase == .chargingToFull || phase == .rechargingToFull) && !status.isACConnected {
            return "AC power disconnected during charging phase"
        }

        // Temperature check
        if status.temperature >= 45 {
            return String(format: "Battery temperature too high (%.1f\u{00B0}C)", status.temperature)
        }

        // Thermal state check
        let thermalState = ProcessInfo.processInfo.thermalState
        if thermalState == .serious || thermalState == .critical {
            return "System thermal state is critical"
        }

        return nil
    }

    private func abortCalibration(reason: String) {
        stopMonitoring()
        releaseSleepAssertion()

        lock.lock()
        _state.phase = .cancelled
        lock.unlock()

        Task { try? await helperClient.resetToDefault() }

        persistState()
        publishState()
        onPhaseChange?(.cancelled)
        onAbort?(reason)
        clearPersistedState()
    }

    private func transitionTo(_ newPhase: Phase, status: BatteryStatus) {
        lock.lock()
        _state.phase = newPhase
        _state.phaseStartDate = Date()
        _state.percentAtPhaseStart = status.currentPercent
        lock.unlock()

        switch newPhase {
        case .dischargingToFloor:
            // Inhibit charging, keep awake
            Task { try? await helperClient.setInhibitCharging(enabled: true) }
            acquireSleepAssertion()

        case .rechargingToFull:
            // Allow charging, release sleep assertion
            releaseSleepAssertion()
            Task { try? await helperClient.setInhibitCharging(enabled: false) }

        case .complete:
            // Done — release everything, reset helper
            releaseSleepAssertion()
            stopMonitoring()
            Task { try? await helperClient.resetToDefault() }
            clearPersistedState()
            UserDefaults.standard.set(Date().timeIntervalSince1970, forKey: "lastCalibrationDate")

        default:
            break
        }

        onPhaseChange?(newPhase)
    }

    // MARK: - Monitoring

    private func startMonitoring() {
        monitor.start { [weak self] _, status in
            self?.evaluate(status: status)
        }

        let timer = DispatchSource.makeTimerSource(queue: .global(qos: .utility))
        timer.schedule(deadline: .now() + checkInterval, repeating: checkInterval)
        timer.setEventHandler { [weak self] in
            guard let self, let status = self.monitor.currentStatus() else { return }
            self.evaluate(status: status)
        }
        timer.resume()
        checkTimer = timer
    }

    private func stopMonitoring() {
        checkTimer?.cancel()
        checkTimer = nil
        monitor.stop()
    }

    // MARK: - Sleep Assertion

    private func acquireSleepAssertion() {
        guard !hasSleepAssertion else { return }
        let result = IOPMAssertionCreateWithName(
            kIOPMAssertionTypePreventUserIdleSystemSleep as CFString,
            IOPMAssertionLevel(kIOPMAssertionLevelOn),
            "Aidente battery calibration in progress" as CFString,
            &sleepAssertionID
        )
        hasSleepAssertion = (result == kIOReturnSuccess)
    }

    private func releaseSleepAssertion() {
        guard hasSleepAssertion else { return }
        IOPMAssertionRelease(sleepAssertionID)
        hasSleepAssertion = false
    }

    // MARK: - Persistence

    private func persistState() {
        lock.lock()
        let state = _state
        lock.unlock()

        if let data = try? JSONEncoder().encode(state) {
            try? data.write(to: Self.stateFileURL, options: .atomic)
        }
    }

    private func clearPersistedState() {
        try? FileManager.default.removeItem(at: Self.stateFileURL)
    }

    private func publishState() {
        lock.lock()
        let state = _state
        lock.unlock()
        onStateChange?(state)
    }
}
