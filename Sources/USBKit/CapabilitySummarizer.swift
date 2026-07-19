/// Turns a `CableCapability` into plain-English sentences for display.
/// Pure and deterministic — no I/O.
public enum CapabilitySummarizer {
    public static func summarize(_ cable: CableCapability?) -> [String] {
        guard let cable else { return [] }

        var lines: [String] = []

        // Sentence 1: charging (+ data when known).
        let power = cable.maxPowerWatts.map { "up to \($0) W" }
        if cable.dataSpeed != .unknown {
            let data = cable.dataSpeed.displayName
            if let power {
                lines.append("This cable can charge at \(power) and move data at \(data).")
            } else {
                lines.append("This cable moves data at \(data).")
            }
        } else if let power {
            lines.append("This cable can charge at \(power).")
        }

        // Sentence 2: capabilities or the no-e-marker caveat.
        if !cable.hasEMarker && cable.dataSpeed == .unknown {
            lines.append("It has no identification chip, so its data speed can't be read — it's likely a basic charge-only cable.")
        } else {
            var features: [String] = []
            if cable.supportsThunderbolt { features.append("Thunderbolt") }
            if cable.supportsDisplayPort { features.append("video output over USB-C") }
            if cable.isOptical { features.append("an optical link") }
            if !features.isEmpty {
                lines.append("It supports \(joinEnglish(features)).")
            }
        }

        // Sentence 3: who made the cable, when the e-marker reports it.
        if let vendorName = cable.eMarker?.vendorName {
            lines.append("Made by \(vendorName)")
        }

        // Sentence 4: e-marker rated limits, when fully known.
        if let amps = cable.eMarker?.ratedCurrentAmps,
           let volts = cable.eMarker?.ratedMaxVolts,
           let watts = cable.eMarker?.ratedWatts {
            lines.append("Cable rated for \(amps) A at up to \(volts) V (~\(watts) W)")
        }

        return lines
    }

    /// Joins ["a"], ["a","b"], ["a","b","c"] as "a", "a and b", "a, b and c".
    private static func joinEnglish(_ items: [String]) -> String {
        switch items.count {
        case 0: return ""
        case 1: return items[0]
        case 2: return "\(items[0]) and \(items[1])"
        default:
            let head = items.dropLast().joined(separator: ", ")
            return "\(head) and \(items.last!)"
        }
    }
}
