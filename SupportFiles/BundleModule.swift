#if !SWIFT_PACKAGE
import Foundation

extension Bundle {
    /// In Xcode (non-SPM) builds, `Bundle.module` resolves to `Bundle.main`
    /// so that bundled resources (Wattly PDFs, USBKit usb.ids) are found inside the .app bundle.
    static let module = Bundle.main
}
#endif
