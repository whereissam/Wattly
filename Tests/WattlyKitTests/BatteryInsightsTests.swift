import XCTest
@testable import WattlyKit

final class BatteryInsightsTests: XCTestCase {
    let now = Date(timeIntervalSince1970: 1_800_000_000)

    private func session(daysAgo: Double, from: Int, to: Int, watts: Double = 30) -> ChargeSession {
        let end = now.addingTimeInterval(-daysAgo * 86_400)
        return ChargeSession(start: end.addingTimeInterval(-3600), end: end, startPercent: from,
                             endPercent: to, avgWatts: watts, minTemp: 30, maxTemp: 32)
    }

    func testChargeHabitsMediansAndShare() {
        let sessions = [session(daysAgo: 1, from: 20, to: 80),
                        session(daysAgo: 3, from: 40, to: 100),
                        session(daysAgo: 6, from: 30, to: 100, watts: 60)]
        let h = BatteryInsights.chargeHabits(sessions, now: now)!
        XCTAssertEqual(h.sessionCount, 3)
        XCTAssertEqual(h.typicalStart, 30)
        XCTAssertEqual(h.typicalEnd, 100)
        XCTAssertEqual(h.fullChargeShare, 2.0 / 3.0, accuracy: 0.001)
        XCTAssertEqual(h.averageWatts, 40, accuracy: 0.001)
    }

    func testChargeHabitsPerWeekUsesAtLeastAWeek() {
        // Two sessions today must not read as fourteen a week.
        let h = BatteryInsights.chargeHabits([session(daysAgo: 0.1, from: 50, to: 80),
                                              session(daysAgo: 0.2, from: 40, to: 60)], now: now)!
        XCTAssertEqual(h.perWeek, 2, accuracy: 0.01)
    }

    func testChargeHabitsIgnoresOldSessions() {
        XCTAssertNil(BatteryInsights.chargeHabits([session(daysAgo: 40, from: 20, to: 80)], now: now))
    }

    private func live(minutesAgo: Double, percent: Int, temp: Double = 30) -> LiveSample {
        LiveSample(date: now.addingTimeInterval(-minutesAgo * 60), percent: percent, temperature: temp, watts: 10)
    }

    func testChargeExposureIsTimeWeighted() {
        // 60 min at 90%, then 60 min at 50% (one sample a minute).
        let samples = (0..<120).map { i in live(minutesAgo: Double(120 - i), percent: i < 60 ? 90 : 50) }
        let e = BatteryInsights.chargeExposure(samples)!
        XCTAssertEqual(e.atOrAbove80, 60.0 / 119.0, accuracy: 0.01)
        XCTAssertEqual(e.atOrAbove95, 0)
    }

    func testLongGapsDoNotCountAsTime() {
        // A 5-hour gap at 100% (Mac asleep) counts as at most 10 minutes.
        var samples = (0..<60).map { i in live(minutesAgo: Double(400 - i), percent: 50) }
        samples.append(live(minutesAgo: 340, percent: 100))
        samples.append(live(minutesAgo: 40, percent: 50))
        let e = BatteryInsights.chargeExposure(samples)!
        XCTAssertLessThan(e.atOrAbove95, 0.2)
    }

    func testExposureNeedsHalfAnHour() {
        XCTAssertNil(BatteryInsights.chargeExposure((0..<10).map { live(minutesAgo: Double($0), percent: 80) }))
    }

    func testHeatExposureMinutesAbove35() {
        let samples = (0..<90).map { i in live(minutesAgo: Double(90 - i), percent: 50, temp: i < 30 ? 37 : 30) }
        let h = BatteryInsights.heatExposure(samples)!
        XCTAssertEqual(h.minutesAtOrAbove35, 30, accuracy: 0.5)
        XCTAssertEqual(h.maximum, 37)
    }

    func testHourlyProfileAveragesByHourOfDay() {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = TimeZone(identifier: "UTC")!
        let day = cal.startOfDay(for: now)
        let hours = [PowerHourSample(hourStart: day.addingTimeInterval(9 * 3600), sumWatts: 100, count: 10),
                     PowerHourSample(hourStart: day.addingTimeInterval(-86_400 + 9 * 3600), sumWatts: 300, count: 10),
                     PowerHourSample(hourStart: day.addingTimeInterval(14 * 3600), sumWatts: 50, count: 5)]
        let p = BatteryInsights.hourlyProfile(hours, calendar: cal)
        XCTAssertEqual(p[9]!, 20, accuracy: 0.001)
        XCTAssertEqual(p[14]!, 10, accuracy: 0.001)
        XCTAssertNil(p[3])
    }

    func testProjectedDate() {
        let d = BatteryInsights.projectedDate(health: 90, dailyLoss: 0.01, now: now)!
        XCTAssertEqual(d.timeIntervalSince(now) / 86_400, 1000, accuracy: 0.01)
        XCTAssertNil(BatteryInsights.projectedDate(health: 79, dailyLoss: 0.01, now: now))
        XCTAssertNil(BatteryInsights.projectedDate(health: 90, dailyLoss: 0, now: now))
        XCTAssertNil(BatteryInsights.projectedDate(health: 99, dailyLoss: 0.0001, now: now))
    }
}
