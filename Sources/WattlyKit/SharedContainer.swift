import Foundation

/// Provides a shared directory accessible by both the main app and the widget extension.
///
/// Tries the App Group container first (requires entitlements). Falls back to the user's
/// Application Support directory, which works for non-sandboxed Developer ID builds.
public enum SharedContainer {

    /// App Group identifier shared between the app and widget extension.
    public static let appGroupIdentifier = BundleIDs.appGroup

    /// Cached shared directory URL (resolved once).
    public static let sharedDirectory: URL = {
        let dir: URL
        if let groupURL = FileManager.default.containerURL(
            forSecurityApplicationGroupIdentifier: appGroupIdentifier
        ) {
            dir = groupURL.appendingPathComponent("Wattly", isDirectory: true)
        } else {
            // Fallback for unsigned / development builds without entitlements
            let appSupport = try! FileManager.default.url(
                for: .applicationSupportDirectory, in: .userDomainMask,
                appropriateFor: nil, create: true
            )
            dir = appSupport.appendingPathComponent("Wattly", isDirectory: true)
        }
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        migrateFromAppSupport(to: dir)
        return dir
    }()

    /// Legacy Application Support directory used before the App Group migration.
    private static var legacyDirectory: URL {
        let appSupport = try! FileManager.default.url(
            for: .applicationSupportDirectory, in: .userDomainMask,
            appropriateFor: nil, create: true
        )
        return appSupport.appendingPathComponent("Wattly", isDirectory: true)
    }

    /// One-time migration: copy data files from legacy Application Support to the shared container.
    private static func migrateFromAppSupport(to newDir: URL) {
        let legacy = legacyDirectory
        // Skip if new dir IS the legacy dir (fallback case)
        guard legacy.path != newDir.path else { return }

        let filesToMigrate = ["battery-history.json", "widget-state.json"]
        for file in filesToMigrate {
            let oldFile = legacy.appendingPathComponent(file)
            let newFile = newDir.appendingPathComponent(file)
            guard FileManager.default.fileExists(atPath: oldFile.path),
                  !FileManager.default.fileExists(atPath: newFile.path) else { continue }
            try? FileManager.default.copyItem(at: oldFile, to: newFile)
        }
    }

    /// One serial queue for every write into the container, so writes keep
    /// their order and never run on the caller's thread. Opening a file here
    /// can block until the user answers macOS's "access data from other
    /// apps" prompt; on the main thread that froze the whole app.
    private static let writeQueue = DispatchQueue(label: "tw.wattly.shared-container.write", qos: .utility)

    public static func write(_ data: Data, to url: URL) {
        writeQueue.async {
            try? data.write(to: url, options: .atomic)
        }
    }

    /// Blocks until queued writes are on disk (call on quit).
    public static func flushWrites() {
        writeQueue.sync {}
    }
}
