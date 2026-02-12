import Foundation

/// Provides a shared directory accessible by both the main app and the widget extension.
///
/// Tries the App Group container first (requires entitlements). Falls back to the user's
/// Application Support directory, which works for non-sandboxed Developer ID builds.
public enum SharedContainer {

    /// App Group identifier shared between the app and widget extension.
    public static let appGroupIdentifier = "group.com.aidente.app"

    /// Shared directory for cross-process data files.
    ///
    /// Resolution order:
    /// 1. App Group container (`~/Library/Group Containers/<group-id>/`)
    /// 2. Fallback: `~/Library/Application Support/Aidente/`
    public static var sharedDirectory: URL {
        if let groupURL = FileManager.default.containerURL(
            forSecurityApplicationGroupIdentifier: appGroupIdentifier
        ) {
            let dir = groupURL.appendingPathComponent("Aidente", isDirectory: true)
            try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
            return dir
        }
        // Fallback for unsigned / development builds without entitlements
        let appSupport = try! FileManager.default.url(
            for: .applicationSupportDirectory, in: .userDomainMask,
            appropriateFor: nil, create: true
        )
        let dir = appSupport.appendingPathComponent("Aidente", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }
}
