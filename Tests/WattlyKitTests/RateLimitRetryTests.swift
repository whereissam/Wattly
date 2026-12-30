import XCTest
@testable import WattlyKit

/// The helper accepts one SMC write per 5 s; two writes in a row used to drop the second.
final class RateLimitRetryTests: XCTestCase {
    private struct RateLimited: Error {}

    func testRetriesUntilTheWriteGoesThrough() async {
        var calls = 0
        let ok = await ChargeLimitController.retryingRateLimit(delayNanos: 1_000) {
            calls += 1
            if calls < 2 { throw RateLimited() }
        }
        XCTAssertTrue(ok)
        XCTAssertEqual(calls, 2)
    }

    func testGivesUpAfterTheLastAttempt() async {
        var calls = 0
        let ok = await ChargeLimitController.retryingRateLimit(attempts: 3, delayNanos: 1_000) {
            calls += 1
            throw RateLimited()
        }
        XCTAssertFalse(ok)
        XCTAssertEqual(calls, 3)
    }
}
