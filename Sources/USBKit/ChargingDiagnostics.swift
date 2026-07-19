import Foundation

/// Turns charging wattage inputs into a plain-English bottleneck diagnostic.
/// Pure and deterministic — no I/O.
public enum ChargingDiagnostics {
    /// Relative tolerance (percent) for treating a measured draw as "approximately"
    /// equal to a target wattage. PD chargers and cables negotiate in discrete
    /// profile steps (5V/9V/15V/20V…) and real-world draw rarely lands exactly on
    /// a nominal rating, so a flat ±10% band absorbs normal negotiation/conversion
    /// slack while still catching a genuine bottleneck. The boundary is inclusive.
    private static let toleranceFractionPercent = 10

    public static func diagnostics(
        cableWatts: Int?,
        chargerMaxWatts: Int?,
        drawWatts: Int?,
        batteryFull: Bool
    ) -> [Diagnostic] {
        if batteryFull {
            return [
                Diagnostic(
                    kind: .charging,
                    severity: .info,
                    title: "Battery full, not charging",
                    detail: "The battery is at 100% and isn't drawing charge current."
                )
            ]
        }

        // No fabricating a verdict without both the actual draw and the charger's ceiling.
        guard let draw = drawWatts, let chargerMax = chargerMaxWatts else {
            return []
        }

        if let cable = cableWatts, cable < chargerMax, isApprox(draw, cable) {
            return [
                Diagnostic(
                    kind: .charging,
                    severity: .warning,
                    title: "Cable is limiting charging speed",
                    detail: "This cable is rated for \(cable)W, but the charger can supply up to \(chargerMax)W. A higher-rated cable would charge faster."
                )
            ]
        }

        if isApprox(draw, chargerMax) {
            return [
                Diagnostic(
                    kind: .charging,
                    severity: .good,
                    title: "Charging well at \(draw)W",
                    detail: "The charger is supplying close to its maximum of \(chargerMax)W."
                )
            ]
        }

        return [
            Diagnostic(
                kind: .charging,
                severity: .info,
                title: "Charging at \(draw)W (charger can do up to \(chargerMax)W)",
                detail: "Charging speed may be limited by the battery's charge curve, temperature, or another factor rather than the cable."
            )
        ]
    }

    /// True when `value` is within ±10% of `target`, boundary inclusive.
    /// Uses integer math (`|value - target| * 100 <= target * 10`) to avoid
    /// floating-point rounding surprises right at the boundary.
    private static func isApprox(_ value: Int, _ target: Int) -> Bool {
        abs(value - target) * 100 <= target * toleranceFractionPercent
    }
}
