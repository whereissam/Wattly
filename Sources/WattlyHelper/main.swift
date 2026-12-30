import Foundation
import WattlyKit

// MARK: - Signal Handling (async-signal-safe)

// Signal handlers must only call async-signal-safe functions.
// We use dispatch sources instead of signal() to handle termination
// signals safely — the handler runs on a GCD queue, not in signal context.

func installSignalHandlers() {
    let signals: [Int32] = [SIGTERM, SIGINT, SIGHUP]

    for sig in signals {
        // Block the signal so it doesn't terminate the process
        signal(sig, SIG_IGN)

        // Handle it via a dispatch source instead (runs on a normal queue)
        let source = DispatchSource.makeSignalSource(signal: sig, queue: .main)
        source.setEventHandler {
            // Stop a forced discharge (unsafe without us); keep the limit, so
            // a helper restart or update doesn't charge to 100%. Uninstall
            // resets fully through prepareForUninstall first.
            Watchdog.shared.releaseDischarge()
            AuditLog.shared.log(action: "signal_received",
                                key: "signal=\(sig)",
                                result: "discharge stopped, limit kept")
            ShutdownTracker.shared.markCleanShutdown()
            exit(0)
        }
        source.resume()

        // Keep a strong reference so the source isn't deallocated
        _signalSources.append(source)
    }
}

// Must keep dispatch sources alive for the lifetime of the process
nonisolated(unsafe) var _signalSources: [any DispatchSourceSignal] = []

// MARK: - Main

// Check if previous shutdown was clean (must be before any log writes)
ShutdownTracker.shared.markStarted()

let shutdownStatus = ShutdownTracker.shared.statusDescription
AuditLog.shared.log(action: "daemon_starting",
                    key: "last_shutdown=\(shutdownStatus)")

// Install signal handlers for clean shutdown
installSignalHandlers()

// Start watchdog (stops a discharge if the app's heartbeat stops)
Watchdog.shared.start()

// A forced discharge left by a crashed run would drain the battery; stop it.
// The limit stays: resetting it here charged the Mac to 100% after every
// helper update. The app re-applies whatever it wants once it connects.
Watchdog.shared.releaseDischarge()

// Start the always-on fan control loop (no-op on fanless Macs). Reconciles any
// crash residue and enforces the active fan policy under the thermal safety guard.
FanLoopController.shared.start()

// Set up XPC listener
let delegate = HelperDelegate()
let listener = NSXPCListener(machServiceName: kWattlyHelperMachServiceName)
listener.delegate = delegate
listener.resume()

AuditLog.shared.log(action: "daemon_started",
                    key: "service=\(kWattlyHelperMachServiceName)")

// Run forever
RunLoop.main.run()
