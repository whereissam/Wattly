import Foundation
import Security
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

    /// Code requirement every connecting client must satisfy before it is allowed
    /// to drive privileged SMC writes.
    ///
    /// Team-scoped (not pinned to a single bundle identifier) so that both the
    /// Aidente app and the first-party `aidente-cli`, which share this Apple
    /// Developer team, are accepted while any other / unsigned process is rejected.
    /// `anchor apple generic` ties the chain back to Apple, so the team OU cannot
    /// be forged by a self-signed certificate.
    nonisolated(unsafe) private static let clientRequirement: SecRequirement? = {
        let text = "anchor apple generic and certificate leaf[subject.OU] = \"7G8HX9M7MF\"" as CFString
        var requirement: SecRequirement?
        guard SecRequirementCreateWithString(text, [], &requirement) == errSecSuccess else {
            return nil
        }
        return requirement
    }()

    /// Verify the connecting peer's code signature.
    ///
    /// Release builds require the peer to be signed by our Apple Developer team
    /// (see `clientRequirement`). Without this check any local process — including
    /// unsigned malware running as the user — could open the helper's Mach service
    /// and invoke privileged operations such as force-discharge, charge inhibit, or
    /// manual fan control. DEBUG builds bypass the check so unsigned local dev
    /// builds can still talk to a locally-run helper.
    private func verifyPeer(_ connection: NSXPCConnection) -> Bool {
        let pid = connection.processIdentifier

#if DEBUG
        AuditLog.shared.log(action: "peer_check", key: "pid=\(pid)",
                            result: "accepted (DEBUG: signature check bypassed)")
        return true
#else
        guard let requirement = Self.clientRequirement else {
            // Fail closed: if we cannot build the requirement we must not trust the peer.
            AuditLog.shared.log(action: "peer_check", key: "pid=\(pid)",
                                result: "rejected: requirement unavailable")
            return false
        }

        // Identify the peer by its audit token rather than its pid. The audit token
        // pins the exact peer process for the lifetime of the connection and is not
        // subject to the PID-reuse race that affects processIdentifier.
        guard let token = Self.auditToken(of: connection) else {
            AuditLog.shared.log(action: "peer_check", key: "pid=\(pid)",
                                result: "rejected: audit token unavailable")
            return false
        }
        var tokenCopy = token
        let tokenData = Data(bytes: &tokenCopy, count: MemoryLayout<audit_token_t>.size)

        let attributes = [kSecGuestAttributeAudit: tokenData] as CFDictionary
        var code: SecCode?
        let copyStatus = SecCodeCopyGuestWithAttributes(nil, attributes, [], &code)
        guard copyStatus == errSecSuccess, let guestCode = code else {
            AuditLog.shared.log(action: "peer_check", key: "pid=\(pid)",
                                result: "rejected: SecCodeCopyGuest \(copyStatus)")
            return false
        }

        let validity = SecCodeCheckValidity(guestCode, [], requirement)
        guard validity == errSecSuccess else {
            AuditLog.shared.log(action: "peer_check", key: "pid=\(pid)",
                                result: "rejected: invalid signature (\(validity))")
            return false
        }

        AuditLog.shared.log(action: "peer_check", key: "pid=\(pid)", result: "accepted")
        return true
#endif
    }

    /// Extract the peer's audit token from the XPC connection.
    ///
    /// `NSXPCConnection` only exposes the audit token through its KVC-accessible
    /// `auditToken` property; the Obj-C runtime boxes the `audit_token_t` struct
    /// into an `NSValue`. If the property is ever unavailable we return nil and the
    /// caller fails closed (rejects the connection).
    private static func auditToken(of connection: NSXPCConnection) -> audit_token_t? {
        let key = "auditToken"
        guard connection.responds(to: NSSelectorFromString(key)),
              let value = connection.value(forKey: key) as? NSValue else {
            return nil
        }
        var token = audit_token_t()
        withUnsafeMutableBytes(of: &token) { raw in
            value.getValue(raw.baseAddress!, size: raw.count)
        }
        return token
    }
}
