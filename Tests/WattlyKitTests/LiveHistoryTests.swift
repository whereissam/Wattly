import XCTest
@testable import WattlyKit

final class LiveHistoryTests: XCTestCase {
    private func sample(_ offset: TimeInterval, _ percent: Int = 80, base: Date) -> LiveSample {
        LiveSample(date: base.addingTimeInterval(offset), percent: percent, temperature: 30, watts: nil)
    }

    func testSkipsSamplesUnderAMinuteApart() {
        let history = LiveHistory(fileURL: nil)
        let base = Date()
        XCTAssertTrue(history.record(sample(0, base: base)))
        XCTAssertFalse(history.record(sample(30, base: base)))
        XCTAssertTrue(history.record(sample(60, base: base)))
        XCTAssertEqual(history.samples(now: base.addingTimeInterval(60)).count, 2)
    }

    func testDropsSamplesOlderThanTheWindow() {
        let history = LiveHistory(fileURL: nil)
        let base = Date()
        history.record(sample(0, 90, base: base))
        history.record(sample(LiveHistory.window + 120, 70, base: base))
        let kept = history.samples(now: base.addingTimeInterval(LiveHistory.window + 120))
        XCTAssertEqual(kept.map(\.percent), [70])
    }

    func testPersistsAcrossInstances() throws {
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("live-history-\(UUID().uuidString).json")
        defer { try? FileManager.default.removeItem(at: url) }
        let first = LiveHistory(fileURL: url)
        first.record(LiveSample(date: Date(), percent: 77, temperature: 31, watts: 9.5))
        first.flush()
        let second = LiveHistory(fileURL: url)
        XCTAssertEqual(second.samples().map(\.percent), [77])
        XCTAssertEqual(second.samples().first?.watts, 9.5)
    }
}
