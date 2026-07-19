import Foundation

/// Derives non-alarming trust/authenticity signals from a decoded cable e-marker.
///
/// Signals state facts (e.g. "vendor not registered", "rating outside spec") rather
/// than judgments ("fake", "dangerous") — the user draws their own conclusion.
public enum TrustSignalEngine {

    /// Maximum rated power (watts) within the USB-PD spec's range.
    private static let maxSpecWatts = 240
    /// Maximum rated voltage within the USB-PD spec's range.
    private static let maxSpecVolts = 50

    /// Computes trust signals for a cable's e-marker, or `[]` when there is none
    /// (a basic passive cable without an e-marker is normal, not flagged).
    public static func signals(for eMarker: CableEMarker?) -> [TrustSignal] {
        guard let eMarker else { return [] }

        var signals: [TrustSignal] = []

        let isBlankIdentity = eMarker.vendorID == 0 && eMarker.productID == 0
        if isBlankIdentity {
            signals.append(TrustSignal(
                severity: .warning,
                title: "Blank e-marker identity",
                detail: "This cable's e-marker reports vendor ID 0x0000 and product ID 0x0000, meaning it has no identity programmed."
            ))
        } else if eMarker.vendorName == nil {
            // Only surface "unregistered vendor" when the VID itself is meaningful.
            // A blank identity (VID 0) already explains the missing vendor name via
            // the warning above — repeating it here would be redundant noise.
            signals.append(TrustSignal(
                severity: .info,
                title: "Vendor not in the USB-IF list",
                detail: "VID \(hex(eMarker.vendorID)) is not in the USB-IF list."
            ))
        }

        let wattsOutOfRange = (eMarker.ratedWatts ?? 0) > maxSpecWatts
        let voltsOutOfRange = (eMarker.ratedMaxVolts ?? 0) > maxSpecVolts
        if wattsOutOfRange || voltsOutOfRange {
            signals.append(TrustSignal(
                severity: .warning,
                title: "Power rating outside USB-PD range",
                detail: powerRatingDetail(ratedWatts: eMarker.ratedWatts, ratedMaxVolts: eMarker.ratedMaxVolts)
            ))
        }

        return signals
    }

    private static func powerRatingDetail(ratedWatts: Int?, ratedMaxVolts: Int?) -> String {
        var parts: [String] = []
        if let ratedWatts, ratedWatts > maxSpecWatts {
            parts.append("\(ratedWatts) W, which exceeds the \(maxSpecWatts) W USB-PD maximum")
        }
        if let ratedMaxVolts, ratedMaxVolts > maxSpecVolts {
            parts.append("\(ratedMaxVolts) V, which exceeds the \(maxSpecVolts) V USB-PD maximum")
        }
        return "This cable's e-marker reports " + parts.joined(separator: " and ") + "."
    }

    private static func hex(_ value: Int) -> String {
        String(format: "0x%04X", value)
    }
}
