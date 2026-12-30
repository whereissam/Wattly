import Foundation
import BatteryKit

/// XPC client for communicating with the privileged helper daemon.
/// Provides async Swift API wrapping the @objc XPC protocol.
public final class HelperClient: @unchecked Sendable {

    private var connection: NSXPCConnection?
    private let lock = NSLock()

    /// Heartbeat timer — sends periodic pings so the helper watchdog
    /// knows the app is alive.
    private var heartbeatTimer: DispatchSourceTimer?
    private let heartbeatInterval: TimeInterval = 10.0

    public init() {}

    deinit {
        stopHeartbeat()
        disconnect()
    }

    // MARK: - Connection Management

    /// Establish XPC connection to the helper daemon.
    public func connect() {
        lock.lock()
        defer { lock.unlock() }

        guard connection == nil else { return }

        let conn = NSXPCConnection(machServiceName: kWattlyHelperMachServiceName,
                                   options: .privileged)
        conn.remoteObjectInterface = NSXPCInterface(with: WattlyHelperProtocol.self)

        conn.invalidationHandler = { [weak self] in
            self?.lock.lock()
            self?.connection = nil
            self?.lock.unlock()
        }

        conn.resume()
        connection = conn
        startHeartbeat()
    }

    /// Disconnect from the helper daemon.
    public func disconnect() {
        lock.lock()
        defer { lock.unlock() }

        stopHeartbeat()
        connection?.invalidate()
        connection = nil
    }

    /// Whether the client is currently connected.
    public var isConnected: Bool {
        lock.lock()
        defer { lock.unlock() }
        return connection != nil
    }

    // MARK: - API

    /// Read current battery status via the helper.
    public func getStatus() async throws -> BatteryStatus {
        return try await withCheckedThrowingContinuation { rawCont in
            let cont = ResumeOnce(rawCont)
            guard let proxy = proxy(failing: cont) else { return }
            proxy.getStatus { data, error in
                if let error {
                    cont.resume(throwing: error)
                } else if let data {
                    do {
                        let status = try JSONDecoder().decode(BatteryStatus.self, from: data)
                        cont.resume(returning: status)
                    } catch {
                        cont.resume(throwing: error)
                    }
                } else {
                    cont.resume(throwing: helperError(.smcReadFailed, "No data returned"))
                }
            }
        }
    }

    /// Set charge limit via the helper (requires root).
    public func setChargeLimit(percent: Int) async throws {
        try await withCheckedThrowingContinuation { (rawCont: CheckedContinuation<Void, Error>) in
            let cont = ResumeOnce(rawCont)
            guard let proxy = proxy(failing: cont) else { return }
            proxy.setChargeLimit(percent: percent) { error in
                if let error {
                    cont.resume(throwing: error)
                } else {
                    cont.resume()
                }
            }
        }
    }

    /// Enable/disable charging inhibition via the helper (requires root).
    public func setInhibitCharging(enabled: Bool) async throws {
        try await withCheckedThrowingContinuation { (rawCont: CheckedContinuation<Void, Error>) in
            let cont = ResumeOnce(rawCont)
            guard let proxy = proxy(failing: cont) else { return }
            proxy.setInhibitCharging(enabled: enabled) { error in
                if let error {
                    cont.resume(throwing: error)
                } else {
                    cont.resume()
                }
            }
        }
    }

    /// Set MagSafe LED color via the helper (requires root).
    /// Values: 1=auto, 3=green, 4=orange.
    public func setMagSafeLED(value: UInt8) async throws {
        try await withCheckedThrowingContinuation { (rawCont: CheckedContinuation<Void, Error>) in
            let cont = ResumeOnce(rawCont)
            guard let proxy = proxy(failing: cont) else { return }
            proxy.setMagSafeLED(value: value) { error in
                if let error {
                    cont.resume(throwing: error)
                } else {
                    cont.resume()
                }
            }
        }
    }

    /// Enable/disable force discharge (CH0I) via the helper (requires root).
    public func setForceDischarge(enabled: Bool) async throws {
        try await withCheckedThrowingContinuation { (rawCont: CheckedContinuation<Void, Error>) in
            let cont = ResumeOnce(rawCont)
            guard let proxy = proxy(failing: cont) else { return }
            proxy.setForceDischarge(enabled: enabled) { error in
                if let error {
                    cont.resume(throwing: error)
                } else {
                    cont.resume()
                }
            }
        }
    }

    /// Reset all charging controls to default via the helper.
    public func resetToDefault() async throws {
        try await withCheckedThrowingContinuation { (rawCont: CheckedContinuation<Void, Error>) in
            let cont = ResumeOnce(rawCont)
            guard let proxy = proxy(failing: cont) else { return }
            proxy.resetToDefault { error in
                if let error {
                    cont.resume(throwing: error)
                } else {
                    cont.resume()
                }
            }
        }
    }

    /// Get helper version info. Returns (protocolVersion, buildInfo).
    public func getVersion() async throws -> (version: Int, build: String) {
        return try await withCheckedThrowingContinuation { rawCont in
            let cont = ResumeOnce(rawCont)
            guard let proxy = proxy(failing: cont) else { return }
            proxy.getVersion { version, build, error in
                if let error {
                    cont.resume(throwing: error)
                } else {
                    cont.resume(returning: (version, build))
                }
            }
        }
    }

    /// Read the last N audit log entries from the helper.
    public func getAuditLog(count: Int = 100) async throws -> [String] {
        return try await withCheckedThrowingContinuation { rawCont in
            let cont = ResumeOnce(rawCont)
            guard let proxy = proxy(failing: cont) else { return }
            proxy.getAuditLog(count: count) { data, error in
                if let error {
                    cont.resume(throwing: error)
                } else if let data {
                    do {
                        let entries = try JSONDecoder().decode([String].self, from: data)
                        cont.resume(returning: entries)
                    } catch {
                        cont.resume(throwing: error)
                    }
                } else {
                    cont.resume(returning: [])
                }
            }
        }
    }

    /// Read all detectable SMC key values from the helper.
    public func readSMCKeyValues() async throws -> [String: String] {
        return try await withCheckedThrowingContinuation { rawCont in
            let cont = ResumeOnce(rawCont)
            guard let proxy = proxy(failing: cont) else { return }
            proxy.readSMCKeyValues { data, error in
                if let error {
                    cont.resume(throwing: error)
                } else if let data {
                    do {
                        let values = try JSONDecoder().decode([String: String].self, from: data)
                        cont.resume(returning: values)
                    } catch {
                        cont.resume(throwing: error)
                    }
                } else {
                    cont.resume(returning: [:])
                }
            }
        }
    }

    /// Get helper diagnostics info (shutdown status, etc.).
    public func getHelperDiagnostics() async throws -> [String: String] {
        return try await withCheckedThrowingContinuation { rawCont in
            let cont = ResumeOnce(rawCont)
            guard let proxy = proxy(failing: cont) else { return }
            proxy.getHelperDiagnostics { data, error in
                if let error {
                    cont.resume(throwing: error)
                } else if let data {
                    do {
                        let info = try JSONDecoder().decode([String: String].self, from: data)
                        cont.resume(returning: info)
                    } catch {
                        cont.resume(throwing: error)
                    }
                } else {
                    cont.resume(returning: [:])
                }
            }
        }
    }

    /// Read a single SMC key value (first byte).
    public func readSMCKey(_ key: String) async throws -> UInt8 {
        return try await withCheckedThrowingContinuation { rawCont in
            let cont = ResumeOnce(rawCont)
            guard let proxy = proxy(failing: cont) else { return }
            proxy.readSMCKey(key: key) { value, error in
                if let error {
                    cont.resume(throwing: error)
                } else {
                    cont.resume(returning: value)
                }
            }
        }
    }

    /// Get session info from the helper (active session, connection count).
    public func getSessionInfo() async throws -> [String: String] {
        return try await withCheckedThrowingContinuation { rawCont in
            let cont = ResumeOnce(rawCont)
            guard let proxy = proxy(failing: cont) else { return }
            proxy.getSessionInfo { data, error in
                if let error {
                    cont.resume(throwing: error)
                } else if let data {
                    do {
                        let info = try JSONDecoder().decode([String: String].self, from: data)
                        cont.resume(returning: info)
                    } catch {
                        cont.resume(throwing: error)
                    }
                } else {
                    cont.resume(returning: [:])
                }
            }
        }
    }

    /// Reset charging to default and clean up logs before uninstall.
    public func prepareForUninstall() async throws {
        try await withCheckedThrowingContinuation { (rawCont: CheckedContinuation<Void, Error>) in
            let cont = ResumeOnce(rawCont)
            guard let proxy = proxy(failing: cont) else { return }
            proxy.prepareForUninstall { error in
                if let error {
                    cont.resume(throwing: error)
                } else {
                    cont.resume()
                }
            }
        }
    }

    /// Read fan capabilities, status, temperatures and safety state from the helper.
    public func getFanInfo() async throws -> FanInfoSnapshot {
        return try await withCheckedThrowingContinuation { rawCont in
            let cont = ResumeOnce(rawCont)
            guard let proxy = proxy(failing: cont) else { return }
            proxy.getFanInfo { data, error in
                if let error {
                    cont.resume(throwing: error)
                } else if let data {
                    do {
                        let snapshot = try JSONDecoder().decode(FanInfoSnapshot.self, from: data)
                        cont.resume(returning: snapshot)
                    } catch {
                        cont.resume(throwing: error)
                    }
                } else {
                    cont.resume(throwing: helperError(.smcReadFailed, "No fan data returned"))
                }
            }
        }
    }

    /// Set the fan control policy (auto / manual RPM / curve) via the helper.
    public func setFanPolicy(_ policy: FanControlPolicy) async throws {
        let data = try JSONEncoder().encode(policy)
        try await withCheckedThrowingContinuation { (rawCont: CheckedContinuation<Void, Error>) in
            let cont = ResumeOnce(rawCont)
            guard let proxy = proxy(failing: cont) else { return }
            proxy.setFanPolicy(policyJSON: data) { error in
                if let error {
                    cont.resume(throwing: error)
                } else {
                    cont.resume()
                }
            }
        }
    }

    /// Wake the Mac and allow charging at `date` (nil cancels). Needs helper v10.
    public func scheduleChargeResume(at date: Date?) async throws {
        try await withCheckedThrowingContinuation { (rawCont: CheckedContinuation<Void, Error>) in
            let cont = ResumeOnce(rawCont)
            guard let proxy = proxy(failing: cont) else { return }
            proxy.scheduleChargeResume(timestamp: date?.timeIntervalSince1970 ?? 0) { error in
                if let error {
                    cont.resume(throwing: error)
                } else {
                    cont.resume()
                }
            }
        }
    }

    // MARK: - Private

    /// Proxy whose connection errors fail the pending call.
    ///
    /// When the helper isn't installed or crashes, XPC calls the proxy's error
    /// handler and never the reply block. Before, that handler ignored the
    /// error, so the call waited forever and callers could not tell it failed.
    private func proxy<T: Sendable>(failing call: ResumeOnce<T>) -> WattlyHelperProtocol? {
        lock.lock()
        defer { lock.unlock() }

        guard let conn = connection else {
            call.resume(throwing: helperError(.smcReadFailed, "Not connected to helper daemon"))
            return nil
        }
        guard let proxy = conn.remoteObjectProxyWithErrorHandler({ error in
            call.resume(throwing: error)
        }) as? WattlyHelperProtocol else {
            call.resume(throwing: helperError(.smcReadFailed, "Failed to get XPC proxy"))
            return nil
        }
        return proxy
    }

    // MARK: - Heartbeat

    private func startHeartbeat() {
        stopHeartbeat()
        let timer = DispatchSource.makeTimerSource(queue: .global(qos: .utility))
        timer.schedule(deadline: .now() + heartbeatInterval, repeating: heartbeatInterval)
        timer.setEventHandler { [weak self] in
            self?.sendHeartbeat()
        }
        timer.resume()
        heartbeatTimer = timer
    }

    private func stopHeartbeat() {
        heartbeatTimer?.cancel()
        heartbeatTimer = nil
    }

    private func sendHeartbeat() {
        lock.lock()
        let conn = connection
        lock.unlock()
        // Fire-and-forget: errors are ignored, the helper's watchdog handles timeouts.
        guard let proxy = conn?.remoteObjectProxyWithErrorHandler({ _ in }) as? WattlyHelperProtocol else { return }
        proxy.heartbeat { _ in
            // Ignore heartbeat errors — watchdog will handle timeout
        }
    }
}

/// Resumes a continuation at most once. An XPC call can end through the
/// reply block or the proxy's error handler; whichever comes first wins.
final class ResumeOnce<T: Sendable>: @unchecked Sendable {
    private var continuation: CheckedContinuation<T, Error>?
    private let lock = NSLock()

    init(_ continuation: CheckedContinuation<T, Error>) {
        self.continuation = continuation
    }

    private func take() -> CheckedContinuation<T, Error>? {
        lock.lock()
        defer { lock.unlock() }
        let c = continuation
        continuation = nil
        return c
    }

    func resume(returning value: T) { take()?.resume(returning: value) }
    func resume(throwing error: Error) { take()?.resume(throwing: error) }
}

extension ResumeOnce where T == Void {
    func resume() { take()?.resume() }
}
