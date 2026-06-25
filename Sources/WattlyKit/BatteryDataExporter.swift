import Foundation

/// Exports the locally-collected historical battery data to CSV or JSON for
/// power users. Pure value type — callers gather the data from the persistence
/// singletons (`BatteryHistory`, `PowerHistory`, `StressScoreEngine`,
/// `TimelineStore`) and pass it in, which keeps this fully unit-testable.
///
/// Stays within the local/deterministic design freeze: no network, no helper.
public struct BatteryDataExporter: Sendable {

    public enum Format: String, Sendable {
        case csv
        case json
    }

    public let batteryHistory: [BatterySample]
    public let powerHistory: [PowerHourSample]
    public let stressScores: [DailyStressScore]
    public let chargeSessions: [ChargeSession]
    public let timeline: [TimelineEvent]
    public let generatedAt: Date

    public init(
        batteryHistory: [BatterySample],
        powerHistory: [PowerHourSample],
        stressScores: [DailyStressScore],
        chargeSessions: [ChargeSession] = [],
        timeline: [TimelineEvent],
        generatedAt: Date
    ) {
        self.batteryHistory = batteryHistory
        self.powerHistory = powerHistory
        self.stressScores = stressScores
        self.chargeSessions = chargeSessions
        self.timeline = timeline
        self.generatedAt = generatedAt
    }

    /// Suggested file name (without directory) for the given format.
    public func suggestedFileName(for format: Format) -> String {
        "wattly-battery-data.\(format.rawValue)"
    }

    /// Encoded export bytes for the given format.
    public func export(as format: Format) throws -> Data {
        switch format {
        case .json: return try jsonData()
        case .csv:  return Data(csvString().utf8)
        }
    }

    // MARK: - JSON

    /// Combined JSON document holding every dataset plus an export timestamp.
    private struct Document: Encodable {
        let generatedAt: Date
        let batteryHistory: [BatterySample]
        let powerHistory: [PowerHourSample]
        let stressScores: [DailyStressScore]
        let chargeSessions: [ChargeSession]
        let timeline: [TimelineEvent]
    }

    public func jsonData() throws -> Data {
        let doc = Document(
            generatedAt: generatedAt,
            batteryHistory: batteryHistory,
            powerHistory: powerHistory,
            stressScores: stressScores,
            chargeSessions: chargeSessions,
            timeline: timeline
        )
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        encoder.dateEncodingStrategy = .iso8601
        return try encoder.encode(doc)
    }

    // MARK: - CSV

    /// Multi-section CSV: one `# Section` block per dataset, each with its own
    /// header row. Opens in any text editor and imports section-by-section into
    /// a spreadsheet.
    public func csvString() -> String {
        let iso = ISO8601DateFormatter()
        func ts(_ date: Date) -> String { iso.string(from: date) }

        var out: [String] = []
        out.append("# Wattly Battery Data Export")
        out.append("# Generated: \(ts(generatedAt))")
        out.append("")

        out.append("# Battery History")
        out.append("date,maxCapacity_mAh,designCapacity_mAh,cycleCount,healthPercent")
        for s in batteryHistory {
            out.append(row(ts(s.date), s.maxCapacity, s.designCapacity, s.cycleCount,
                           String(format: "%.2f", s.healthPercent)))
        }
        out.append("")

        out.append("# Power History (hourly)")
        out.append("hourStart,averageWatts,sampleCount")
        for p in powerHistory {
            out.append(row(ts(p.hourStart), String(format: "%.3f", p.averageWatts), p.count))
        }
        out.append("")

        out.append("# Daily Stress Scores")
        out.append("date,score,level,hoursAbove90,avgChargingTemp,cyclesFraction,hoursHighChargeRate,hoursExtremeTemp")
        for d in stressScores {
            out.append(row(ts(d.date), d.score, d.level.rawValue,
                           String(format: "%.2f", d.hoursAbove90),
                           String(format: "%.1f", d.avgChargingTemp),
                           String(format: "%.3f", d.cyclesFraction),
                           String(format: "%.2f", d.hoursHighChargeRate),
                           String(format: "%.2f", d.hoursExtremeTemp)))
        }
        out.append("")

        out.append("# Charge Sessions")
        out.append("start,end,durationSeconds,startPercent,endPercent,avgWatts,minTemp,maxTemp")
        for c in chargeSessions {
            out.append(row(ts(c.start), ts(c.end), Int(c.duration.rounded()),
                           c.startPercent, c.endPercent,
                           String(format: "%.1f", c.avgWatts),
                           String(format: "%.1f", c.minTemp),
                           String(format: "%.1f", c.maxTemp)))
        }
        out.append("")

        out.append("# Timeline Events")
        out.append("date,kind,title,subtitle")
        for e in timeline {
            out.append(row(ts(e.date), e.kind.rawValue, e.title, e.subtitle ?? ""))
        }

        return out.joined(separator: "\n").appending("\n")
    }

    // MARK: - CSV helpers

    /// Build a CSV row from heterogeneous values, escaping each field.
    private func row(_ values: Any...) -> String {
        values.map { Self.escapeCSVField("\($0)") }.joined(separator: ",")
    }

    /// Quote a field if it contains a comma, quote, or newline; double internal quotes.
    static func escapeCSVField(_ field: String) -> String {
        guard field.contains(",") || field.contains("\"") || field.contains("\n") || field.contains("\r") else {
            return field
        }
        return "\"" + field.replacingOccurrences(of: "\"", with: "\"\"") + "\""
    }
}
