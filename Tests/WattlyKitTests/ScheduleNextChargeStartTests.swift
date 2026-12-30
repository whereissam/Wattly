import XCTest
@testable import WattlyKit

final class ScheduleNextChargeStartTests: XCTestCase {
    private var calendar: Calendar = {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = TimeZone(identifier: "Asia/Taipei")!
        return c
    }()

    private func date(_ day: Int, _ hour: Int, _ minute: Int = 0) -> Date {
        calendar.date(from: DateComponents(year: 2026, month: 12, day: day, hour: hour, minute: minute))!
    }

    private func controller(_ entries: [ScheduleEntry], percent: Int = 80) -> ScheduleController {
        let c = ScheduleController()
        c.batteryStatusProvider = { (percent: percent, minutesToFull: nil) }
        c.setEntries(entries)
        return c
    }

    func testReadyByStartsEarlyEnoughToFinish() {
        // 80% → 100% at the default 1.5 min per % is 30 min: start 07:30 for 08:00.
        let entry = ScheduleEntry(name: "Charge by morning", mode: .readyBy, days: Set(Weekday.allCases),
                                  endTime: DateComponents(hour: 8, minute: 0), targetPercent: 100, outsidePercent: 80)
        let next = controller([entry]).nextChargeStart(after: date(10, 23), calendar: calendar)
        XCTAssertEqual(next, date(11, 7, 30))
    }

    func testWindowStartsAtItsStartTime() {
        let entry = ScheduleEntry(name: "Night", mode: .window, days: Set(Weekday.allCases),
                                  startTime: DateComponents(hour: 22, minute: 0), targetPercent: 100, outsidePercent: 80)
        XCTAssertEqual(controller([entry]).nextChargeStart(after: date(10, 12), calendar: calendar), date(10, 22))
    }

    func testIgnoresLoweringAndDisabledEntriesAndOtherDays() {
        let lowering = ScheduleEntry(name: "Lower", mode: .window, days: Set(Weekday.allCases),
                                     startTime: DateComponents(hour: 22), targetPercent: 60, outsidePercent: 80)
        let disabled = ScheduleEntry(name: "Off", enabled: false, mode: .window, days: Set(Weekday.allCases),
                                     startTime: DateComponents(hour: 22), targetPercent: 100, outsidePercent: 80)
        // 2026-12-10 is a Thursday; this one only runs on Sundays.
        let sunday = ScheduleEntry(name: "Sun", mode: .window, days: [.sunday],
                                   startTime: DateComponents(hour: 22), targetPercent: 100, outsidePercent: 80)
        XCTAssertNil(controller([lowering, disabled, sunday]).nextChargeStart(after: date(10, 12), calendar: calendar))
    }

    func testAlreadyFullNeedsNoReadyByStart() {
        let entry = ScheduleEntry(name: "Charge by morning", mode: .readyBy, days: Set(Weekday.allCases),
                                  endTime: DateComponents(hour: 8), targetPercent: 100, outsidePercent: 80)
        XCTAssertNil(controller([entry], percent: 100).nextChargeStart(after: date(10, 23), calendar: calendar))
    }
}
