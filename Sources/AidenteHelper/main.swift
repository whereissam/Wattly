import Foundation
import AidenteKit

// MARK: - Signal Handlers

/// Install signal handlers to reset charging on termination.
func installSignalHandlers() {
    let handler: @convention(c) (Int32) -> Void = { signal in
        AuditLog.shared.log(action: "signal_received",
                            key: "signal=\(signal)",
                            result: "resetting to safe state")
        Watchdog.shared.resetToSafeState()
        exit(0)
    }

    signal(SIGTERM, handler)
    signal(SIGINT, handler)
    signal(SIGHUP, handler)
}

// MARK: - Main

AuditLog.shared.log(action: "daemon_starting")

// Install signal handlers for clean shutdown
installSignalHandlers()

// Start watchdog (resets charging if app heartbeat stops)
Watchdog.shared.start()

// Reset to safe state on startup (in case previous run crashed mid-write)
Watchdog.shared.resetToSafeState()

// Set up XPC listener
let delegate = HelperDelegate()
let listener = NSXPCListener(machServiceName: kAidenteHelperMachServiceName)
listener.delegate = delegate
listener.resume()

AuditLog.shared.log(action: "daemon_started",
                    key: "service=\(kAidenteHelperMachServiceName)")

// Run forever
RunLoop.main.run()
