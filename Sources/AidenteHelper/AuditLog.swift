import Foundation
import AidenteKit

/// Append-only audit log for all privileged SMC operations.
/// Ring buffer: keeps last 1000 entries in ~/Library/Logs/Aidente/audit.log
final class AuditLog: @unchecked Sendable {
    static let shared = AuditLog()

    private let logDir: URL
    private let logFile: URL
    private let queue = DispatchQueue(label: "\(BundleIDs.helper).audit")
    private let maxEntries = 1000

    private init() {
        let home = FileManager.default.homeDirectoryForCurrentUser
        logDir = home.appendingPathComponent("Library/Logs/Aidente")
        logFile = logDir.appendingPathComponent("audit.log")

        // Ensure directory exists
        try? FileManager.default.createDirectory(at: logDir, withIntermediateDirectories: true)
    }

    /// URL of the log directory, exposed for cleanup.
    var directoryURL: URL { logDir }

    /// Read the last `count` log entries (thread-safe).
    func readEntries(count: Int = 1000) -> [String] {
        queue.sync {
            guard let content = try? String(contentsOf: logFile, encoding: .utf8) else {
                return []
            }
            let lines = content.components(separatedBy: "\n").filter { !$0.isEmpty }
            return Array(lines.suffix(count))
        }
    }

    /// Log an SMC operation.
    func log(action: String, key: String? = nil, oldValue: String? = nil,
             newValue: String? = nil, result: String = "ok") {
        let timestamp = ISO8601DateFormatter().string(from: Date())
        var parts = [timestamp, "helper", action]
        if let k = key { parts.append("key=\(k)") }
        if let o = oldValue { parts.append("old=\(o)") }
        if let n = newValue { parts.append("new=\(n)") }
        parts.append("result=\(result)")

        let line = parts.joined(separator: " ") + "\n"

        queue.async { [logFile, maxEntries] in
            // Append line
            if let handle = try? FileHandle(forWritingTo: logFile) {
                handle.seekToEndOfFile()
                handle.write(Data(line.utf8))
                handle.closeFile()
            } else {
                try? line.write(to: logFile, atomically: true, encoding: .utf8)
            }

            // Trim to maxEntries
            if let content = try? String(contentsOf: logFile, encoding: .utf8) {
                var lines = content.components(separatedBy: "\n").filter { !$0.isEmpty }
                if lines.count > maxEntries {
                    lines = Array(lines.suffix(maxEntries))
                    let trimmed = lines.joined(separator: "\n") + "\n"
                    try? trimmed.write(to: logFile, atomically: true, encoding: .utf8)
                }
            }
        }
    }
}
