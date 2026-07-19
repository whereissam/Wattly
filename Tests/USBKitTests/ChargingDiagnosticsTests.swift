import XCTest
@testable import USBKit

/// Tolerance note: `ChargingDiagnostics` treats a measured draw as "approximately"
/// a target wattage when it is within ±10% of that target (inclusive boundary).
/// PD chargers/cables negotiate in discrete profile steps and conversion losses
/// mean drawn wattage rarely lands exactly on a nominal rating, so a flat 10%
/// band absorbs normal slack while still catching a real bottleneck. These tests
/// pin the boundary at exactly 10% (still "approx") and just past it (not "approx").
final class ChargingDiagnosticsTests: XCTestCase {
    func testBatteryFull() {
        let diagnostics = ChargingDiagnostics.diagnostics(
            cableWatts: 60, chargerMaxWatts: 100, drawWatts: 0, batteryFull: true
        )
        XCTAssertEqual(diagnostics.count, 1)
        XCTAssertEqual(diagnostics[0].kind, .charging)
        XCTAssertEqual(diagnostics[0].severity, .info)
        XCTAssertEqual(diagnostics[0].title, "Battery full, not charging")
    }

    func testBatteryFullNeedsNoWattages() {
        let diagnostics = ChargingDiagnostics.diagnostics(
            cableWatts: nil, chargerMaxWatts: nil, drawWatts: nil, batteryFull: true
        )
        XCTAssertEqual(diagnostics.count, 1)
        XCTAssertEqual(diagnostics[0].title, "Battery full, not charging")
    }

    func testNoDrawWattsEmitsNothing() {
        let diagnostics = ChargingDiagnostics.diagnostics(
            cableWatts: 60, chargerMaxWatts: 100, drawWatts: nil, batteryFull: false
        )
        XCTAssertTrue(diagnostics.isEmpty)
    }

    func testNoChargerMaxWattsEmitsNothing() {
        let diagnostics = ChargingDiagnostics.diagnostics(
            cableWatts: 60, chargerMaxWatts: nil, drawWatts: 50, batteryFull: false
        )
        XCTAssertTrue(diagnostics.isEmpty)
    }

    func testCableIsLimitingChargingSpeed() {
        // cableWatts(60) < chargerMax(100), draw(58) within 10% of 60 (54...66).
        let diagnostics = ChargingDiagnostics.diagnostics(
            cableWatts: 60, chargerMaxWatts: 100, drawWatts: 58, batteryFull: false
        )
        XCTAssertEqual(diagnostics.count, 1)
        XCTAssertEqual(diagnostics[0].kind, .charging)
        XCTAssertEqual(diagnostics[0].severity, .warning)
        XCTAssertEqual(diagnostics[0].title, "Cable is limiting charging speed")
    }

    func testCableLimitingToleranceBoundaryInclusive() {
        // draw(54) is exactly 10% below cableWatts(60) -> still "approx".
        let diagnostics = ChargingDiagnostics.diagnostics(
            cableWatts: 60, chargerMaxWatts: 100, drawWatts: 54, batteryFull: false
        )
        XCTAssertEqual(diagnostics.first?.title, "Cable is limiting charging speed")
    }

    func testCableLimitingToleranceJustPastBoundary() {
        // draw(53) is just past 10% below cableWatts(60) -> not "approx" to cable,
        // and also not approx to chargerMax(100) -> falls through to the info branch.
        let diagnostics = ChargingDiagnostics.diagnostics(
            cableWatts: 60, chargerMaxWatts: 100, drawWatts: 53, batteryFull: false
        )
        XCTAssertEqual(diagnostics.first?.title, "Charging at 53W (charger can do up to 100W)")
        XCTAssertEqual(diagnostics.first?.severity, .info)
    }

    func testCableEqualToChargerMaxSkipsCableLimitingBranch() {
        // cableWatts == chargerMax, so "cableWatts < chargerMax" is false;
        // draw(100) is approx to chargerMax -> "Charging well".
        let diagnostics = ChargingDiagnostics.diagnostics(
            cableWatts: 100, chargerMaxWatts: 100, drawWatts: 100, batteryFull: false
        )
        XCTAssertEqual(diagnostics.first?.title, "Charging well at 100W")
        XCTAssertEqual(diagnostics.first?.severity, .good)
    }

    func testChargingWellAtChargerMax() {
        // draw(95) within 10% of chargerMax(100).
        let diagnostics = ChargingDiagnostics.diagnostics(
            cableWatts: nil, chargerMaxWatts: 100, drawWatts: 95, batteryFull: false
        )
        XCTAssertEqual(diagnostics.count, 1)
        XCTAssertEqual(diagnostics[0].kind, .charging)
        XCTAssertEqual(diagnostics[0].severity, .good)
        XCTAssertEqual(diagnostics[0].title, "Charging well at 95W")
    }

    func testChargingWellToleranceBoundaryInclusive() {
        // draw(90) is exactly 10% below chargerMax(100) -> still "approx".
        let diagnostics = ChargingDiagnostics.diagnostics(
            cableWatts: nil, chargerMaxWatts: 100, drawWatts: 90, batteryFull: false
        )
        XCTAssertEqual(diagnostics.first?.title, "Charging well at 90W")
    }

    func testChargingWellToleranceJustPastBoundary() {
        // draw(89) is just past 10% below chargerMax(100) -> falls to the info branch.
        let diagnostics = ChargingDiagnostics.diagnostics(
            cableWatts: nil, chargerMaxWatts: 100, drawWatts: 89, batteryFull: false
        )
        XCTAssertEqual(diagnostics.first?.title, "Charging at 89W (charger can do up to 100W)")
        XCTAssertEqual(diagnostics.first?.severity, .info)
    }

    func testChargingInfoFallbackNoCableWatts() {
        let diagnostics = ChargingDiagnostics.diagnostics(
            cableWatts: nil, chargerMaxWatts: 100, drawWatts: 50, batteryFull: false
        )
        XCTAssertEqual(diagnostics.count, 1)
        XCTAssertEqual(diagnostics[0].kind, .charging)
        XCTAssertEqual(diagnostics[0].severity, .info)
        XCTAssertEqual(diagnostics[0].title, "Charging at 50W (charger can do up to 100W)")
    }
}
