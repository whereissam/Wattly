import SwiftUI
import LucideIcons

/// Bridge Lucide NSImage into SwiftUI with proper template rendering and sizing.
///
/// Unlike SF Symbols, `Image(nsImage:)` does NOT respond to `.font()` / `.scaledFont()`
/// for sizing — it always renders at the NSImage's `.size`. We pre-set the size here so
/// the image fits naturally alongside SF Symbols in the same context.
extension Image {
    init(lucide icon: NSImage, pointSize: CGFloat = 16) {
        let tpl = icon.copy() as! NSImage
        tpl.isTemplate = true
        tpl.size = NSSize(width: pointSize, height: pointSize)
        self.init(nsImage: tpl)
    }
}
