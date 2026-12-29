import Foundation
import Security

/// Turns SMJobBless failures (CFErrorDomainLaunchd codes) into a sentence a user
/// can act on, instead of "The operation couldn't be completed (… error 4.)".
public enum HelperInstallError {
    /// ServiceManagement's kSMError* codes, as reported in CFErrorDomainLaunchd.
    enum Code: Int {
        case internalFailure = 2
        case invalidSignature = 3
        case authorizationFailure = 4
        case toolNotValid = 5
        case jobNotFound = 6
        case serviceUnavailable = 7
        case jobPlistNotFound = 8
        case jobMustBeEnabled = 9
        case invalidPlist = 10
    }

    public static func message(code: Int, appIsTeamSigned: Bool) -> String {
        // Unsigned / ad-hoc builds can never bless the helper: the helper's
        // SMAuthorizedClients requirement names a signing team. Say so first,
        // because the raw launchd code (usually 3, 4 or 5) hides it.
        if !appIsTeamSigned {
            return "This copy of Wattly isn't code-signed, so macOS won't install the helper. "
                + "Use a signed release build, or build with ./scripts/build.sh --sign."
        }
        switch Code(rawValue: code) {
        case .authorizationFailure:
            return "macOS didn't authorize the helper install. Check that the app and helper are signed by the same team, then try again."
        case .invalidSignature, .toolNotValid:
            return "The helper's code signature doesn't match the app. Reinstall Wattly from a signed release build."
        case .jobPlistNotFound, .invalidPlist:
            return "The helper's launchd configuration is missing from the app bundle. Reinstall Wattly."
        case .jobMustBeEnabled:
            return "The helper is disabled in System Settings › General › Login Items & Extensions. Allow Wattly there, then try again."
        case .serviceUnavailable, .internalFailure, .jobNotFound, .none:
            return "macOS couldn't install the helper (launchd error \(code)). Restart your Mac and try again."
        }
    }

    /// True when the running app is signed with a Developer team identifier
    /// (not unsigned or ad-hoc signed).
    public static func currentAppIsTeamSigned() -> Bool {
        var code: SecCode?
        guard SecCodeCopySelf([], &code) == errSecSuccess, let code else { return false }
        var staticCode: SecStaticCode?
        guard SecCodeCopyStaticCode(code, [], &staticCode) == errSecSuccess, let staticCode else { return false }
        var info: CFDictionary?
        guard SecCodeCopySigningInformation(staticCode, SecCSFlags(rawValue: kSecCSSigningInformation), &info) == errSecSuccess,
              let dict = info as? [String: Any] else { return false }
        return (dict[kSecCodeInfoTeamIdentifier as String] as? String)?.isEmpty == false
    }
}
