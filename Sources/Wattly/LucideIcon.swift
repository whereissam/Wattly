import SwiftUI

/// Lucide icon namespace — loads bundled PDF icons as template NSImages.
///
/// All properties are `nonisolated(unsafe)` because `NSImage` is not `Sendable`,
/// but these are effectively immutable after initialization (static lets).
enum Lucide {
    nonisolated(unsafe) static let layoutDashboard = load("layout-dashboard")
    nonisolated(unsafe) static let zap = load("zap")
    nonisolated(unsafe) static let shieldCheck = load("shield-check")
    nonisolated(unsafe) static let trendingUp = load("trending-up")
    nonisolated(unsafe) static let rotateCcw = load("rotate-ccw")
    nonisolated(unsafe) static let calendarClock = load("calendar-clock")
    nonisolated(unsafe) static let panelTop = load("panel-top")
    nonisolated(unsafe) static let bell = load("bell")
    nonisolated(unsafe) static let settings = load("settings")
    nonisolated(unsafe) static let activity = load("activity")
    nonisolated(unsafe) static let heartPulse = load("heart-pulse")
    nonisolated(unsafe) static let clock = load("clock")
    nonisolated(unsafe) static let gauge = load("gauge")
    nonisolated(unsafe) static let badgeCheck = load("badge-check")
    nonisolated(unsafe) static let fileText = load("file-text")
    nonisolated(unsafe) static let circlePlus = load("circle-plus")
    nonisolated(unsafe) static let pencil = load("pencil")
    nonisolated(unsafe) static let trash2 = load("trash-2")
    nonisolated(unsafe) static let chartBar = load("chart-bar")
    nonisolated(unsafe) static let appWindowMac = load("app-window-mac")
    nonisolated(unsafe) static let power = load("power")
    nonisolated(unsafe) static let refreshCw = load("refresh-cw")
    nonisolated(unsafe) static let sparkles = load("sparkles")
    nonisolated(unsafe) static let lock = load("lock")

    private static func load(_ name: String) -> NSImage {
        guard let image = Bundle.module.image(forResource: name) else {
            assertionFailure("Missing Lucide icon: \(name)")
            return NSImage()
        }
        image.isTemplate = true
        return image
    }
}

/// Bridge Lucide NSImage into SwiftUI with proper template rendering and sizing.
///
/// Unlike SF Symbols, `Image(nsImage:)` does NOT respond to `.font()` / `.scaledFont()`
/// for sizing — it always renders at the NSImage's `.size`. We pre-set the size here so
/// the image fits naturally alongside SF Symbols in the same context.
extension Image {
    init(lucide icon: NSImage, pointSize: CGFloat = 16) {
        let sized = icon.copy() as! NSImage
        sized.size = NSSize(width: pointSize, height: pointSize)
        sized.isTemplate = true
        self.init(nsImage: sized)
    }
}
