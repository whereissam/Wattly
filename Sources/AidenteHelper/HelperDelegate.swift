import Foundation
import AidenteKit

/// Handles incoming XPC connections to the helper daemon.
/// Tracks per-session state for fast user switching support.
final class HelperDelegate: NSObject, NSXPCListenerDelegate {

    /// Active session tracking (shared across connections, protected by sessionLock)
    nonisolated(unsafe) static var activeSessionID: Int32 = 0
    nonisolated(unsafe) static var activePID: Int32 = 0
    nonisolated(unsafe) static var connectionCount: Int = 0
    static let sessionLock = NSLock()

    func listener(_ listener: NSXPCListener,
                  shouldAcceptNewConnection connection: NSXPCConnection) -> Bool {

        // Verify the connecting process is signed by us
        guard verifyPeer(connection) else {
            AuditLog.shared.log(action: "connection_rejected",
                                result: "peer verification failed")
            return false
        }

        connection.exportedInterface = NSXPCInterface(with: AidenteHelperProtocol.self)
        connection.exportedObject = HelperService()

        // Track session for fast user switching
        let sessionID = connection.auditSessionIdentifier
        let pid = connection.processIdentifier

        Self.sessionLock.lock()
        let prevSession = Self.activeSessionID
        Self.activeSessionID = sessionID
        Self.activePID = pid
        Self.connectionCount += 1
        Self.sessionLock.unlock()

        if prevSession != 0 && prevSession != sessionID {
            AuditLog.shared.log(action: "session_switched",
                                key: "from=\(prevSession) to=\(sessionID)",
                                result: "limit preserved")
        }

        connection.invalidationHandler = {
            Self.sessionLock.lock()
            Self.connectionCount = max(0, Self.connectionCount - 1)
            Self.sessionLock.unlock()
            AuditLog.shared.log(action: "connection_invalidated",
                                key: "pid=\(pid)")
        }

        connection.resume()
        AuditLog.shared.log(action: "connection_accepted",
                            key: "pid=\(pid) session=\(sessionID)")
        return true
    }

    /// Verify the connecting peer's code signature.
    /// In development, accept all connections. In production, verify the
    /// peer is signed with our team identifier.
    private func verifyPeer(_ connection: NSXPCConnection) -> Bool {
        // Get the peer's audit token
        let pid = connection.processIdentifier
        guard pid > 0 else { return false }

        // In a production build, we would use SecCodeCopyGuestWithAttributes
        // to verify the peer's code signature matches our app's team ID.
        // For now during development, accept all local connections.
        //
        // TODO: Implement full code signature verification before release:
        //   1. SecCodeCopyGuestWithAttributes(nil, [kSecGuestAttributePid: pid])
        //   2. SecCodeCheckValidity(code, .enforceRevocationChecks, requirement)
        //   3. Requirement: "identifier \"com.aidente.app\" and anchor apple generic"

        AuditLog.shared.log(action: "peer_check", key: "pid=\(pid)", result: "accepted")
        return true
    }
}
