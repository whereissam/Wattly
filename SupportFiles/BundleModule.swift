#if !SWIFT_PACKAGE
import Foundation

extension Bundle {
    /// In Xcode (non-SPM) builds, `Bundle.module` resolves to `Bundle.main`
    /// so that PDF resources in Sources/Aidente/Resources/ are found inside the .app bundle.
    static let module = Bundle.main
}
#endif
