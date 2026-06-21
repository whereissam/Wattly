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

        let conn = NSXPCConnection(machServiceName: kAidenteHelperMachServiceName,
                                   options: .privileged)
        conn.remoteObjectInterface = NSXPCInterface(with: AidenteHelperProtocol.self)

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
        let proxy = try getProxy()
        return try await withCheckedThrowingContinuation { cont in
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
        let proxy = try getProxy()
        try await withCheckedThrowingContinuation { (cont: CheckedContinuation<Void, Error>) in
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
        let proxy = try getProxy()
        try await withCheckedThrowingContinuation { (cont: CheckedContinuation<Void, Error>) in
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
        let proxy = try getProxy()
        try await withCheckedThrowingContinuation { (cont: CheckedContinuation<Void, Error>) in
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
        let proxy = try getProxy()
        try await withCheckedThrowingContinuation { (cont: CheckedContinuation<Void, Error>) in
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
        let proxy = try getProxy()
        try await withCheckedThrowingContinuation { (cont: CheckedContinuation<Void, Error>) in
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
        let proxy = try getProxy()
        return try await withCheckedThrowingContinuation { cont in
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
        let proxy = try getProxy()
        return try await withCheckedThrowingContinuation { cont in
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
        let proxy = try getProxy()
        return try await withCheckedThrowingContinuation { cont in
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
        let proxy = try getProxy()
        return try await withCheckedThrowingContinuation { cont in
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
        let proxy = try getProxy()
        return try await withCheckedThrowingContinuation { cont in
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
        let proxy = try getProxy()
        return try await withCheckedThrowingContinuation { cont in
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
        let proxy = try getProxy()
        try await withCheckedThrowingContinuation { (cont: CheckedContinuation<Void, Error>) in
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
        let proxy = try getProxy()
        return try await withCheckedThrowingContinuation { cont in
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
        let proxy = try getProxy()
        let data = try JSONEncoder().encode(policy)
        try await withCheckedThrowingContinuation { (cont: CheckedContinuation<Void, Error>) in
            proxy.setFanPolicy(policyJSON: data) { error in
                if let error {
                    cont.resume(throwing: error)
                } else {
                    cont.resume()
                }
            }
        }
    }

    // MARK: - Private

    private func getProxy() throws -> AidenteHelperProtocol {
        lock.lock()
        defer { lock.unlock() }

        guard let conn = connection else {
            throw helperError(.smcReadFailed, "Not connected to helper daemon")
        }

        guard let proxy = conn.remoteObjectProxyWithErrorHandler({ error in
            // Connection error logged but not thrown here — the reply block handles it
        }) as? AidenteHelperProtocol else {
            throw helperError(.smcReadFailed, "Failed to get XPC proxy")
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
        guard let proxy = try? getProxy() else { return }
        proxy.heartbeat { _ in
            // Ignore heartbeat errors — watchdog will handle timeout
        }
    }
}
