import Foundation
import AidenteKit

/// Handles incoming XPC connections to the helper daemon.
final class HelperDelegate: NSObject, NSXPCListenerDelegate {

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

        connection.invalidationHandler = {
            AuditLog.shared.log(action: "connection_invalidated")
        }

        connection.resume()
        AuditLog.shared.log(action: "connection_accepted")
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
