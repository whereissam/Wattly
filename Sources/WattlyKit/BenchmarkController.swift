import Foundation
import BatteryKit
import CIOKit

/// Drives a battery benchmark run: feeds live battery samples into a pure
/// ``BenchmarkEngine``, keeps the system awake so the measurement window stays
/// continuous, and persists the result on completion.
///
/// Purely observational — it never writes to the SMC or touches the helper. The
/// only side effect is an `IOPMAssertion` that prevents idle system sleep while a
/// run is in progress (so sampling isn't interrupted); the display may still sleep.
public final class BenchmarkController: @unchecked Sendable {

    public enum State: Sendable {
        case running
        case completed(BenchmarkResult)
        case aborted(String)
    }

    /// Discharge target — the run stops and records once the battery hits this.
    public var floorPercent: Int = 10

    /// Live progress callback (UI).
    public var onProgress: (@Sendable (BenchmarkLiveSnapshot) -> Void)?
    /// Terminal state callback (UI + persistence already handled internally).
    public var onStateChange: (@Sendable (State) -> Void)?

    private let engine = BenchmarkEngine()
    private let monitor = PowerSourceMonitor()
    private var checkTimer: DispatchSourceTimer?
    private let checkInterval: TimeInterval = 30.0

    private var sleepAssertionID: IOPMAssertionID = 0
    private var hasSleepAssertion = false

    private let lock = NSLock()
    private var _running = false

    public init() {}

    deinit {
        stopMonitoring()
        releaseSleepAssertion()
    }

    public var isRunning: Bool {
        lock.lock()
        defer { lock.unlock() }
        return _running
    }

    /// Start a benchmark. Returns a human-readable reason if it can't begin,
    /// otherwise nil and the run is now active.
    public func start() -> String? {
        guard let status = monitor.currentStatus() else {
            return "Battery status is unavailable."
        }
        guard !status.isACConnected else {
            return "Unplug the charger to run the benchmark."
        }
        guard status.currentPercent > floorPercent + 5 else {
            return "Battery is too low — charge above \(floorPercent + 5)% to run a benchmark."
        }

        engine.floorPercent = floorPercent
        let outcome = engine.start(percent: status.currentPercent,
                                   isACConnected: status.isACConnected,
                                   date: Date())
        guard case .running = outcome else {
            if case .aborted(let reason) = outcome { return reason }
            return "Could not start the benchmark."
        }

        lock.lock(); _running = true; lock.unlock()
        acquireSleepAssertion()
        startMonitoring()
        onStateChange?(.running)
        return nil
    }

    /// Stop the run early. Records a result if enough battery drained, otherwise
    /// reports it as aborted.
    public func cancel() {
        guard isRunning else { return }
        finish(engine.stop(at: Date()))
    }

    // MARK: - Evaluation

    private func evaluate(status: BatteryStatus) {
        guard isRunning else { return }
        let watts = status.voltage * abs(status.amperage) / 1000.0
        let outcome = engine.record(
            percent: status.currentPercent,
            watts: watts,
            temp: status.temperature,
            isACConnected: status.isACConnected,
            date: Date()
        )
        switch outcome {
        case .running:
            if let snapshot = engine.liveSnapshot(at: Date()) {
                onProgress?(snapshot)
            }
        case .completed, .aborted:
            finish(outcome)
        }
    }

    private func finish(_ outcome: BenchmarkOutcome) {
        stopMonitoring()
        releaseSleepAssertion()

        lock.lock(); _running = false; lock.unlock()

        switch outcome {
        case .completed(let result):
            BenchmarkLog.shared.add(result)
            onStateChange?(.completed(result))
        case .aborted(let reason):
            onStateChange?(.aborted(reason))
        case .running:
            onStateChange?(.aborted("Benchmark stopped."))
        }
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
            "Wattly battery benchmark in progress" as CFString,
            &sleepAssertionID
        )
        hasSleepAssertion = (result == kIOReturnSuccess)
    }

    private func releaseSleepAssertion() {
        guard hasSleepAssertion else { return }
        IOPMAssertionRelease(sleepAssertionID)
        hasSleepAssertion = false
    }
}
