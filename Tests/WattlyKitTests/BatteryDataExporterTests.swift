import XCTest
@testable import WattlyKit

final class BatteryDataExporterTests: XCTestCase {

    private func makeExporter() -> BatteryDataExporter {
        let day: TimeInterval = 86_400
        let base = Date(timeIntervalSince1970: 1_700_000_000)
        return BatteryDataExporter(
            batteryHistory: [
                BatterySample(date: base, maxCapacity: 4800, designCapacity: 5000,
                              cycleCount: 120, healthPercent: 96.0),
                BatterySample(date: base + day, maxCapacity: 4790, designCapacity: 5000,
                              cycleCount: 121, healthPercent: 95.8)
            ],
            powerHistory: [
                PowerHourSample(hourStart: base, sumWatts: 30.0, count: 3)
            ],
            stressScores: [
                DailyStressScore(date: base, score: 22, level: .low, hoursAbove90: 0,
                                 avgChargingTemp: 31.5, cyclesFraction: 0.3,
                                 hoursHighChargeRate: 0.1, hoursExtremeTemp: 0, suggestion: nil)
            ],
            chargeSessions: [
                ChargeSession(start: base, end: base + 1800, startPercent: 50, endPercent: 80,
                              avgWatts: 18.0, minTemp: 30, maxTemp: 34)
            ],
            timeline: [
                TimelineEvent(kind: .chargingPaused, title: "Charging paused at 80%",
                              subtitle: "User limit reached", date: base)
            ],
            generatedAt: base
        )
    }

    func testCSVHasAllSectionsAndRows() throws {
        let csv = makeExporter().csvString()
        XCTAssertTrue(csv.contains("# Battery History"))
        XCTAssertTrue(csv.contains("# Power History (hourly)"))
        XCTAssertTrue(csv.contains("# Daily Stress Scores"))
        XCTAssertTrue(csv.contains("# Timeline Events"))
        // Battery rows present
        XCTAssertTrue(csv.contains("4800,5000,120,96.00"))
        // Power average computed from sum/count = 30/3 = 10.000
        XCTAssertTrue(csv.contains("10.000,3"))
        // Stress level rawValue
        XCTAssertTrue(csv.contains(",low,"))
        // Charge session section + row (duration 1800s, 50→80%)
        XCTAssertTrue(csv.contains("# Charge Sessions"))
        XCTAssertTrue(csv.contains("1800,50,80,18.0,30.0,34.0"))
    }

    func testCSVEscapesCommaFields() throws {
        let exporter = BatteryDataExporter(
            batteryHistory: [], powerHistory: [], stressScores: [],
            timeline: [TimelineEvent(kind: .controlStarted,
                                     title: "Limit set to 80%, holding",
                                     subtitle: nil,
                                     date: Date(timeIntervalSince1970: 1_700_000_000))],
            generatedAt: Date(timeIntervalSince1970: 1_700_000_000))
        let csv = exporter.csvString()
        XCTAssertTrue(csv.contains("\"Limit set to 80%, holding\""))
    }

    func testEscapeCSVFieldDoublesQuotes() {
        XCTAssertEqual(BatteryDataExporter.escapeCSVField("plain"), "plain")
        XCTAssertEqual(BatteryDataExporter.escapeCSVField("a,b"), "\"a,b\"")
        XCTAssertEqual(BatteryDataExporter.escapeCSVField("say \"hi\""), "\"say \"\"hi\"\"\"")
    }

    func testJSONRoundTripsStructure() throws {
        let data = try makeExporter().jsonData()
        let obj = try JSONSerialization.jsonObject(with: data) as? [String: Any]
        XCTAssertNotNil(obj)
        XCTAssertNotNil(obj?["generatedAt"])
        XCTAssertEqual((obj?["batteryHistory"] as? [Any])?.count, 2)
        XCTAssertEqual((obj?["powerHistory"] as? [Any])?.count, 1)
        XCTAssertEqual((obj?["stressScores"] as? [Any])?.count, 1)
        XCTAssertEqual((obj?["chargeSessions"] as? [Any])?.count, 1)
        XCTAssertEqual((obj?["timeline"] as? [Any])?.count, 1)
    }

    func testExportFormatDispatch() throws {
        let exporter = makeExporter()
        let csv = try exporter.export(as: .csv)
        let json = try exporter.export(as: .json)
        XCTAssertTrue(String(decoding: csv, as: UTF8.self).hasPrefix("# Wattly Battery Data Export"))
        XCTAssertTrue(String(decoding: json, as: UTF8.self).hasPrefix("{"))
        XCTAssertEqual(exporter.suggestedFileName(for: .json), "wattly-battery-data.json")
    }
}
