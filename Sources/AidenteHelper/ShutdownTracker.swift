import Foundation
import AidenteKit

/// Tracks whether the helper daemon shut down cleanly.
/// On startup, checks for a "running" marker file. If present, the last
/// shutdown was unclean (crash/SIGKILL). Writes the marker on start,
/// removes it on clean shutdown.
final class ShutdownTracker: @unchecked Sendable {
    static let shared = ShutdownTracker()

    private let stateFile: URL
    private let queue = DispatchQueue(label: "\(BundleIDs.helper).shutdown")

    /// Whether the previous shutdown was clean (nil if first run).
    private(set) var lastShutdownClean: Bool?

    private init() {
        let home = FileManager.default.homeDirectoryForCurrentUser
        let dir = home.appendingPathComponent("Library/Logs/Aidente")
        stateFile = dir.appendingPathComponent(".helper-running")
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    }

    /// Call on daemon startup. Checks previous state, then marks as running.
    func markStarted() {
        queue.sync {
            if FileManager.default.fileExists(atPath: stateFile.path) {
                // Marker exists — last shutdown was unclean
                lastShutdownClean = false
            } else {
                // No marker — either first run or last shutdown was clean
                lastShutdownClean = true
            }

            // Write marker
            try? "running".write(to: stateFile, atomically: true, encoding: .utf8)
        }
    }

    /// Call on clean shutdown to remove the marker.
    func markCleanShutdown() {
        queue.sync {
            try? FileManager.default.removeItem(at: stateFile)
        }
    }

    /// Status string for diagnostics.
    var statusDescription: String {
        switch lastShutdownClean {
        case .none: return "first_run"
        case .some(true): return "clean"
        case .some(false): return "unclean"
        }
    }
}
