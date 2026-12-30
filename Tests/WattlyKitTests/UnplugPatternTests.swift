import XCTest
@testable import WattlyKit

final class UnplugPatternTests: XCTestCase {
    private var calendar: Calendar = {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = TimeZone(identifier: "Asia/Taipei")!
        return c
    }()

    /// 2026-12-07 is a Monday.
    private func date(_ day: Int, _ hour: Int, _ minute: Int = 0, month: Int = 12) -> Date {
        calendar.date(from: DateComponents(year: 2026, month: month, day: day, hour: hour, minute: minute))!
    }

    private func pattern(_ unplugs: [Date]) -> UnplugPattern {
        var p = UnplugPattern()
        for u in unplugs { p.record(unpluggedAt: u, pluggedFor: 8 * 3600, calendar: calendar) }
        return p
    }

    func testShortPlugInDoesNotCount() {
        var p = UnplugPattern()
        XCTAssertFalse(p.record(unpluggedAt: date(7, 8), pluggedFor: 20 * 60, calendar: calendar))
        XCTAssertTrue(p.unplugs.isEmpty)
    }

    func testNoPredictionUntilThreeMornings() {
        let p = pattern([date(7, 8, 30), date(8, 8, 40)])          // Mon, Tue
        XCTAssertNil(p.predictedUnplug(on: date(9, 0), calendar: calendar))   // Wed
        XCTAssertEqual(p.morningsRecorded(for: date(9, 0), calendar: calendar), 2)
    }

    func testWeekdayPredictionLeansEarly() {
        let p = pattern([date(7, 8, 30), date(8, 8, 40), date(9, 8, 20), date(10, 8, 50)])
        let predicted = p.predictedUnplug(on: date(11, 0), calendar: calendar)    // Fri
        XCTAssertEqual(predicted, date(11, 8, 20))
    }

    func testOnlyFirstMorningUnplugPerDayCounts() {
        // A second unplug later the same morning doesn't pull the time later.
        let p = pattern([date(7, 8, 0), date(7, 11, 0), date(8, 8, 10), date(9, 8, 5)])
        XCTAssertEqual(p.predictedUnplug(on: date(10, 0), calendar: calendar), date(10, 8, 0))
    }

    func testWeekendsLearnedApart() {
        // Weekday mornings don't predict Saturday.
        let p = pattern([date(7, 8, 30), date(8, 8, 30), date(9, 8, 30), date(10, 8, 30), date(11, 8, 30)])
        XCTAssertNil(p.predictedUnplug(on: date(12, 0), calendar: calendar))      // Sat
        XCTAssertNotNil(p.predictedUnplug(on: date(14, 0), calendar: calendar))   // Mon
    }

    func testScatteredMorningsAreNotAPattern() {
        let p = pattern([date(7, 5, 0), date(8, 8, 0), date(9, 11, 0), date(10, 12, 30)])
        XCTAssertNil(p.predictedUnplug(on: date(11, 0), calendar: calendar))
    }

    func testAfternoonUnplugsIgnored() {
        let p = pattern([date(7, 15), date(8, 15), date(9, 15)])
        XCTAssertNil(p.predictedUnplug(on: date(10, 0), calendar: calendar))
    }

    func testOldUnplugsDropped() {
        var p = pattern([date(1, 8, month: 9)])
        p.record(unpluggedAt: date(7, 8), pluggedFor: 3 * 3600, calendar: calendar)
        XCTAssertEqual(p.unplugs.count, 1)
    }

    func testLeadTimeScalesWithChargeNeeded() {
        XCTAssertEqual(UnplugPattern.leadTime(fromPercent: 50), 100 * 60)      // 2 min per %
        XCTAssertEqual(UnplugPattern.leadTime(fromPercent: 80), 45 * 60)       // floor
        XCTAssertEqual(UnplugPattern.leadTime(fromPercent: 20), 150 * 60)      // cap
    }

    func testShouldStartWindow() {
        let unplug = date(11, 8, 30)
        // At 80% the lead is 45 min: start from 07:45.
        XCTAssertFalse(UnplugPattern.shouldStartTopUp(now: date(11, 7, 40), unplug: unplug, percent: 80))
        XCTAssertTrue(UnplugPattern.shouldStartTopUp(now: date(11, 7, 45), unplug: unplug, percent: 80))
        XCTAssertTrue(UnplugPattern.shouldStartTopUp(now: date(11, 8, 40), unplug: unplug, percent: 80))
        XCTAssertFalse(UnplugPattern.shouldStartTopUp(now: date(11, 8, 50), unplug: unplug, percent: 80))
        XCTAssertFalse(UnplugPattern.shouldStartTopUp(now: date(11, 8, 0), unplug: unplug, percent: 100))
    }

    func testLearnedOverrideEndsOnUnplugAndExpires() {
        let readyBy = date(11, 8, 30)
        let o = ChargeOverride(readyBy: readyBy, previousLimit: 80)
        XCTAssertTrue(o.isLearned)
        XCTAssertTrue(o.endsOnUnplug)
        XCTAssertEqual(o.expiresAt, readyBy.addingTimeInterval(90 * 60))
        XCTAssertFalse(ChargeOverride(expiresAt: readyBy, previousLimit: 80).endsOnUnplug)
    }

    func testOldOverrideFileStillDecodes() throws {
        let json = #"{"mode":"untilUnplug","previousLimit":80}"#.data(using: .utf8)!
        let o = try JSONDecoder().decode(ChargeOverride.self, from: json)
        XCTAssertFalse(o.isLearned)
        XCTAssertTrue(o.endsOnUnplug)
    }
}
