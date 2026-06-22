import Foundation

/// Represents how reliable current charge control is.
public enum ControlConfidence: String, Sendable {
    /// Hardware confirmed, writes verified.
    case full
    /// OS override detected or fallback logic active.
    case degraded
    /// Read-only / advisory mode.
    case observational
}

/// Verifies SMC writes by reading back values after a delay.
/// Detects macOS overriding our writes and manages confidence state.
public final class WriteVerifier: @unchecked Sendable {

    /// Current confidence level.
    public var confidence: ControlConfidence {
        lock.lock()
        defer { lock.unlock() }
        return _confidence
    }

    /// Callback invoked when confidence changes.
    public var onConfidenceChange: (@Sendable (ControlConfidence) -> Void)?

    private var _confidence: ControlConfidence = .full
    private var _lastWrittenKey: String?
    private var _lastWrittenValue: UInt8?
    private var _degradedSince: Date?
    private var _notifiedDegraded = false
    private let lock = NSLock()

    private let helperClient: HelperClient
    private var recoveryTimer: DispatchSourceTimer?

    /// Callback for degraded-too-long notification (>10 minutes).
    public var onDegradedTooLong: (@Sendable () -> Void)?

    public init(helperClient: HelperClient) {
        self.helperClient = helperClient
    }

    deinit {
        stop()
    }

    /// Schedule a verification of a recently written SMC key.
    /// Call this after each inhibit/resume write.
    public func scheduleVerification(key: String, expectedValue: UInt8) {
        lock.lock()
        _lastWrittenKey = key
        _lastWrittenValue = expectedValue
        lock.unlock()

        DispatchQueue.global(qos: .utility).asyncAfter(deadline: .now() + 0.5) { [weak self] in
            self?.verify(key: key, expectedValue: expectedValue, isRetry: false)
        }
    }

    /// Stop all timers and reset state.
    public func stop() {
        recoveryTimer?.cancel()
        recoveryTimer = nil
    }

    // MARK: - Private

    private func verify(key: String, expectedValue: UInt8, isRetry: Bool) {
        Task {
            do {
                let actual = try await helperClient.readSMCKey(key)
                if actual == expectedValue {
                    promoteToFull()
                } else if !isRetry {
                    // Retry once after another 500ms
                    DispatchQueue.global(qos: .utility).asyncAfter(deadline: .now() + 0.5) { [weak self] in
                        self?.verify(key: key, expectedValue: expectedValue, isRetry: true)
                    }
                } else {
                    degradeConfidence()
                }
            } catch {
                if !isRetry {
                    DispatchQueue.global(qos: .utility).asyncAfter(deadline: .now() + 0.5) { [weak self] in
                        self?.verify(key: key, expectedValue: expectedValue, isRetry: true)
                    }
                } else {
                    degradeConfidence()
                }
            }
        }
    }

    private func promoteToFull() {
        lock.lock()
        let wasNotFull = _confidence != .full
        _confidence = .full
        _degradedSince = nil
        _notifiedDegraded = false
        lock.unlock()

        if wasNotFull {
            stopRecoveryTimer()
            onConfidenceChange?(.full)
        }
    }

    private func degradeConfidence() {
        lock.lock()
        let wasFull = _confidence == .full
        _confidence = .degraded
        if _degradedSince == nil {
            _degradedSince = Date()
        }
        lock.unlock()

        if wasFull {
            startRecoveryTimer()
            onConfidenceChange?(.degraded)
        }
    }

    private func startRecoveryTimer() {
        stopRecoveryTimer()
        let timer = DispatchSource.makeTimerSource(queue: .global(qos: .utility))
        timer.schedule(deadline: .now() + 60, repeating: 60)
        timer.setEventHandler { [weak self] in
            self?.attemptRecovery()
        }
        timer.resume()
        recoveryTimer = timer
    }

    private func stopRecoveryTimer() {
        recoveryTimer?.cancel()
        recoveryTimer = nil
    }

    private func attemptRecovery() {
        lock.lock()
        let key = _lastWrittenKey
        let value = _lastWrittenValue
        let degradedSince = _degradedSince
        let notified = _notifiedDegraded
        lock.unlock()

        // Check 10-minute degraded notification
        if let since = degradedSince, !notified,
           Date().timeIntervalSince(since) > 600 {
            lock.lock()
            _notifiedDegraded = true
            lock.unlock()
            onDegradedTooLong?()
        }

        guard let key, let value else { return }
        verify(key: key, expectedValue: value, isRetry: false)
    }
}
