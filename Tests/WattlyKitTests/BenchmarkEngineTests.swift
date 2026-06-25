import XCTest
@testable import WattlyKit

final class BenchmarkEngineTests: XCTestCase {

    private let base = Date(timeIntervalSince1970: 1_700_000_000)

    private func makeEngine() -> BenchmarkEngine {
        let e = BenchmarkEngine()
        e.floorPercent = 10
        e.minDrainPercent = 5
        // Generous gap so widely-spaced test samples aren't treated as sleep;
        // the 300s sleep-detection behaviour has its own dedicated test.
        e.maxSampleGap = 3600
        return e
    }

    func testCompletesAtFloorWithAggregates() {
        let e = makeEngine()
        XCTAssertEqual(e.start(percent: 90, isACConnected: false, date: base), .running)

        // Drain 90 → 10 over 80 minutes, 10 W and 30 °C throughout.
        _ = e.record(percent: 50, watts: 10, temp: 30, isACConnected: false, date: base.addingTimeInterval(40 * 60))
        let outcome = e.record(percent: 10, watts: 10, temp: 30, isACConnected: false, date: base.addingTimeInterval(80 * 60))

        guard case .completed(let result) = outcome else {
            return XCTFail("expected completion, got \(outcome)")
        }
        XCTAssertEqual(result.startPercent, 90)
        XCTAssertEqual(result.endPercent, 10)
        XCTAssertEqual(result.percentDrained, 80)
        XCTAssertEqual(result.durationSeconds, 80 * 60, accuracy: 0.5)
        XCTAssertEqual(result.averageWatts, 10, accuracy: 0.001)
        XCTAssertEqual(result.averageTemperature, 30, accuracy: 0.001)
        // 80% in 80 min → 1 min/%, so a full 100% ≈ 100 min.
        XCTAssertEqual(result.projectedRuntimeSeconds, 100 * 60, accuracy: 0.5)
        XCTAssertFalse(e.isRunning)
    }

    func testStartRefusesOnAC() {
        let e = makeEngine()
        let outcome = e.start(percent: 90, isACConnected: true, date: base)
        guard case .aborted = outcome else { return XCTFail("expected abort on AC") }
        XCTAssertFalse(e.isRunning)
    }

    func testAbortsWhenChargerConnectedMidRun() {
        let e = makeEngine()
        _ = e.start(percent: 80, isACConnected: false, date: base)
        let outcome = e.record(percent: 78, watts: 8, temp: 31, isACConnected: true, date: base.addingTimeInterval(120))
        guard case .aborted(let reason) = outcome else { return XCTFail("expected abort") }
        XCTAssertTrue(reason.lowercased().contains("charger"))
        XCTAssertFalse(e.isRunning)
    }

    func testAbortsOnSleepGap() {
        let e = makeEngine()
        e.maxSampleGap = 300
        _ = e.start(percent: 80, isACConnected: false, date: base)
        // Gap larger than maxSampleGap (300s) → treated as sleep.
        let outcome = e.record(percent: 70, watts: 8, temp: 31, isACConnected: false, date: base.addingTimeInterval(600))
        guard case .aborted(let reason) = outcome else { return XCTFail("expected abort") }
        XCTAssertTrue(reason.lowercased().contains("slept") || reason.lowercased().contains("paused"))
        XCTAssertFalse(e.isRunning)
    }

    func testManualStopWithEnoughDrainCompletes() {
        let e = makeEngine()
        _ = e.start(percent: 80, isACConnected: false, date: base)
        _ = e.record(percent: 73, watts: 9, temp: 32, isACConnected: false, date: base.addingTimeInterval(10 * 60))
        let outcome = e.stop(at: base.addingTimeInterval(10 * 60))
        guard case .completed(let result) = outcome else { return XCTFail("expected completion") }
        XCTAssertEqual(result.percentDrained, 7)
        XCTAssertEqual(result.averageWatts, 9, accuracy: 0.001)
    }

    func testManualStopWithInsufficientDrainAborts() {
        let e = makeEngine()
        _ = e.start(percent: 80, isACConnected: false, date: base)
        _ = e.record(percent: 78, watts: 9, temp: 32, isACConnected: false, date: base.addingTimeInterval(5 * 60))
        let outcome = e.stop(at: base.addingTimeInterval(5 * 60))
        guard case .aborted = outcome else { return XCTFail("expected abort for <5% drain") }
    }

    func testZeroReadingsAreIgnoredInAverages() {
        let e = makeEngine()
        _ = e.start(percent: 80, isACConnected: false, date: base)
        // First sample has no valid watts/temp (0); second does.
        _ = e.record(percent: 75, watts: 0, temp: 0, isACConnected: false, date: base.addingTimeInterval(5 * 60))
        let outcome = e.record(percent: 70, watts: 12, temp: 34, isACConnected: false, date: base.addingTimeInterval(10 * 60))
        let result: BenchmarkResult
        if case .completed(let r) = e.stop(at: base.addingTimeInterval(10 * 60)) { result = r }
        else if case .completed(let r) = outcome { result = r }
        else { return XCTFail("expected completion") }
        XCTAssertEqual(result.averageWatts, 12, accuracy: 0.001)
        XCTAssertEqual(result.averageTemperature, 34, accuracy: 0.001)
    }

    func testLiveSnapshotReportsProgress() {
        let e = makeEngine()
        _ = e.start(percent: 90, isACConnected: false, date: base)
        _ = e.record(percent: 70, watts: 10, temp: 30, isACConnected: false, date: base.addingTimeInterval(20 * 60))
        guard let snap = e.liveSnapshot(at: base.addingTimeInterval(20 * 60)) else {
            return XCTFail("expected snapshot")
        }
        XCTAssertEqual(snap.startPercent, 90)
        XCTAssertEqual(snap.currentPercent, 70)
        XCTAssertEqual(snap.percentDrained, 20)
        // 90 → 70 of an 80-point span (90 → floor 10) = 25%.
        XCTAssertEqual(snap.fraction, 0.25, accuracy: 0.001)
        XCTAssertEqual(snap.averageWatts, 10, accuracy: 0.001)
    }
}
