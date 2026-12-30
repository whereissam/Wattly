import Foundation

/// Turns a port's connection state into a single plain-English headline.
/// Pure and deterministic — no I/O.
///
/// Reading of the "slow/charge-only cable" branch: this fires only when
/// `hasDevice == false` AND the cable's data speed is `.usb2` or `.unknown` —
/// i.e. nothing is actually using the connection for data, so it reads as a
/// charge-only cable. A cable with a real device attached (`hasDevice == true`)
/// over a slow link is left to fall through to the plain "USB device" headline,
/// since the device is genuinely present and in use, just slow.
public enum HeadlineGenerator {
    public static func headline(
        connectionActive: Bool,
        cable: CableCapability?,
        chargerMaxWatts: Int?,
        hasDisplay: Bool,
        hasThunderbolt: Bool,
        hasDevice: Bool
    ) -> String {
        guard connectionActive else { return String(localized: "Nothing connected") }
        if hasThunderbolt { return "Thunderbolt / USB4" }
        if hasDisplay { return String(localized: "USB-C with video") }
        if let chargerMaxWatts { return String(localized: "Charging · \(chargerMaxWatts)W charger") }
        if let cable, !hasDevice, cable.dataSpeed == .usb2 || cable.dataSpeed == .unknown {
            return String(localized: "Slow USB device or charge-only cable")
        }
        return String(localized: "USB device")
    }
}
