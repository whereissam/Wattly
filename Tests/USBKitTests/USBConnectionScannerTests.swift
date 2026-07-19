import XCTest
@testable import USBKit

/// Exercises `USBConnectionScanner`'s correlation pipeline against a stub
/// `IORegistryReading` + `SystemProfiling`, with no real IOKit / subprocess
/// calls involved. `IORegistryReader` (the real IOKit implementation) is
/// exercised on hardware by the Task 13 CLI, not here.
///
/// Port layout used across these tests (see `docs/superpowers/specs/2026-07-17-
/// usbc-cable-capabilities-design.md` for the source registry classes):
/// - Port 1: connected, Thunderbolt-capable (`CIO` transport), e-marker VID
///   `0x2C01` (11265, "Dongguan Arin Electronics" — registered in the bundled
///   `usb.ids`) with an *active* Cable VDO (`0x426A5E5C`, oracle-confirmed:
///   usb4Gen4_80 / 5A / 50V / 240W). A charger power source is attached, so
///   this port also exercises `ChargingDiagnostics` and `ChargerInfo`.
/// - Port 2: connected, USB2-only (no `USB3`/`CIO`), e-marker VID `0x0138`
///   (an unregistered vendor — reused from `TrustSignalEngineTests`), no
///   charger. Exercises the transports-only `DataSpeed` baseline and the
///   "unregistered vendor" trust signal.
/// - Port 3: `ConnectionActive = false` — nothing plugged in.
///
/// Note: a registered vendor (port 1) and a `TrustSignalEngine` warning are
/// mutually exclusive by construction (an unregistered/blank identity is the
/// only realistic trigger, and `CableVDODecoder.decode` always caps ratings
/// within USB-PD spec range) — so "vendorName resolved" and "a trust signal"
/// are verified on separate ports rather than forced onto one, per the task
/// brief's resolved ambiguity.
final class USBConnectionScannerTests: XCTestCase {

    // MARK: - Stubs

    // `[String: Any]` isn't `Sendable`; this stub is immutable and read-only
    // once constructed, so `@unchecked Sendable` is safe here (mirrors the
    // note in the task brief re: stub readers holding non-Sendable state).
    private struct StubReader: IORegistryReading, @unchecked Sendable {
        var nodesByClassName: [String: [[String: Any]]]
        func nodes(matching className: String) -> [[String: Any]] {
            nodesByClassName[className] ?? []
        }
    }

    private struct StubProfiler: SystemProfiling {
        var jsonByDataType: [String: Data]
        func json(dataType: String) -> Data? {
            jsonByDataType[dataType]
        }
    }

    // MARK: - Fixture nodes

    private func hpmNode(port: Int, connectionActive: Bool, activeCable: Bool,
                          superSpeedActive: Bool, transports: [String]) -> [String: Any] {
        [
            "Description": "Port-USB-C@\(port)",
            "ActiveCable": activeCable,
            "OpticalCable": false,
            "IOAccessoryUSBSuperSpeedActive": superSpeedActive,
            "ConnectionActive": connectionActive,
            "PlugOrientation": 0,
            "TransportsSupported": transports,
        ]
    }

    private func powerSourceNode(port: Int) -> [String: Any] {
        [
            "ParentBuiltInPortNumber": port,
            "PowerSourceOptions": [
                ["Max Current (mA)": 3000, "Max Power (mW)": 15000, "Voltage (mV)": 5000],
                ["Max Current (mA)": 5000, "Max Power (mW)": 100000, "Voltage (mV)": 20000],
            ],
        ]
    }

    private func cableIdentityNode(port: Int, vendorID: Int, vdo: UInt32?, productType: String) -> [String: Any] {
        var metadata: [String: Any] = ["Vendor ID": vendorID, "Product ID": 0, "Product Type Description": productType]
        if let vdo { metadata["VDOs"] = [NSNumber(value: vdo)] }
        return [
            "Description": "Port-USB-C@\(port)/CC/SOP'",
            "Vendor ID": vendorID,
            "Product ID": 0,
            "Metadata": metadata,
        ]
    }

    private func makeScanner(adapterWatts: Int? = 95) -> USBConnectionScanner {
        let reader = StubReader(nodesByClassName: [
            // Deliberately out of port-number order (3, 1, 2) so the scanner's
            // final sort-by-portNumber is actually exercised rather than just
            // reflecting input order.
            "AppleHPMInterface": [
                hpmNode(port: 3, connectionActive: false, activeCable: false, superSpeedActive: false,
                        transports: []),
                hpmNode(port: 1, connectionActive: true, activeCable: true, superSpeedActive: true,
                        transports: ["CC", "USB2", "USB3", "CIO"]),
                hpmNode(port: 2, connectionActive: true, activeCable: true, superSpeedActive: false,
                        transports: ["CC", "USB2"]),
            ],
            "IOPortFeaturePowerSource": [
                powerSourceNode(port: 1),
            ],
            "IOPortTransportComponentCC": [
                cableIdentityNode(port: 1, vendorID: 0x2C01, vdo: 0x426A_5E5C, productType: "Active Cable"),
                cableIdentityNode(port: 2, vendorID: 0x0138, vdo: nil, productType: "Passive Cable"),
            ],
        ])
        let profiler = StubProfiler(jsonByDataType: [
            "SPThunderboltDataType": Data("{}".utf8),
            "SPUSBDataType": Data("{}".utf8),
        ])
        return USBConnectionScanner(reader: reader, profiler: profiler,
                                     vendors: VendorDatabase(), adapterWatts: adapterWatts)
    }

    // MARK: - Tests

    func testScanReturnsPortsSortedByPortNumber() {
        let statuses = makeScanner().scan()
        XCTAssertEqual(statuses.map(\.portNumber), [1, 2, 3])
    }

    func testThunderboltPortDecodesCableVDOSpeedAndResolvesVendorName() {
        let statuses = makeScanner().scan()
        let port1 = statuses.first { $0.portNumber == 1 }
        XCTAssertEqual(port1?.connectionActive, true)
        XCTAssertEqual(port1?.cable?.supportsThunderbolt, true)
        // Decoded Cable VDO (0x426A5E5C) overrides the transports-derived baseline.
        XCTAssertEqual(port1?.cable?.dataSpeed, .usb4Gen4_80)
        XCTAssertEqual(port1?.cable?.eMarker?.vendorID, 0x2C01)
        XCTAssertEqual(port1?.cable?.eMarker?.vendorName, "Dongguan Arin Electronics")
        XCTAssertEqual(port1?.cable?.eMarker?.ratedWatts, 240)
        XCTAssertEqual(port1?.cable?.eMarker?.isActive, true)
        XCTAssertEqual(port1?.headline, "Thunderbolt / USB4")
    }

    func testThunderboltPortHasChargingDiagnostic() {
        let statuses = makeScanner().scan()
        let port1 = statuses.first { $0.portNumber == 1 }
        // chargerMaxWatts = 100 (from PowerSourceOptions), drawWatts = adapterWatts (95)
        // -> "Charging well at 95W" per ChargingDiagnostics' ±10% tolerance.
        XCTAssertEqual(port1?.charger?.systemReportedWatts, 95)
        XCTAssertFalse(port1?.diagnostics.isEmpty ?? true)
        XCTAssertTrue(port1?.diagnostics.contains { $0.kind == .charging } ?? false)
        XCTAssertEqual(port1?.diagnostics.first?.title, "Charging well at 95W")
    }

    func testUnregisteredVendorPortProducesTrustSignal() {
        let statuses = makeScanner().scan()
        let port2 = statuses.first { $0.portNumber == 2 }
        XCTAssertEqual(port2?.cable?.eMarker?.vendorID, 0x0138)
        XCTAssertNil(port2?.cable?.eMarker?.vendorName)
        XCTAssertFalse(port2?.trustSignals.isEmpty ?? true)
        XCTAssertTrue(port2?.trustSignals.contains { $0.title == "Vendor not in the USB-IF list" } ?? false)
    }

    func testUsb2OnlyPortUsesTransportsBaselineSpeed() {
        // Port 2 has no USB3/CIO transport, so the transports-derived baseline
        // (not a decoded VDO, since none was present) is plain USB 2.0.
        let statuses = makeScanner().scan()
        let port2 = statuses.first { $0.portNumber == 2 }
        XCTAssertEqual(port2?.cable?.dataSpeed, .usb2)
        XCTAssertEqual(port2?.cable?.supportsThunderbolt, false)
    }

    /// Regression test: port 2 has no `IOPortFeaturePowerSource` node (no
    /// charger attached — e.g. a data-only mouse/hub cable), while port 1
    /// elsewhere in the *same* scan has a charger drawing `adapterWatts`.
    /// The scanner must not fall back to the global `adapterWatts` for a
    /// port with no power evidence of its own — that would fabricate a
    /// charging verdict ("Charging well at 95W" / "Charging · 95W charger")
    /// on a port nothing is charging through.
    func testUnpoweredPortHasNoChargingDiagnosticOrChargingHeadline() {
        let statuses = makeScanner().scan()
        let port2 = statuses.first { $0.portNumber == 2 }
        XCTAssertNil(port2?.charger)
        XCTAssertTrue(port2?.diagnostics.isEmpty ?? false, "expected no charging diagnostic on an unpowered port")
        XCTAssertFalse(port2?.diagnostics.contains { $0.kind == .charging } ?? true)
        XCTAssertNotEqual(port2?.headline, "Charging \u{00B7} 95W charger")
        XCTAssertFalse(port2?.headline.contains("Charging") ?? true, "headline must not claim a charger is present")
    }

    func testDisconnectedPortHasNoCableAndNothingConnectedHeadline() {
        let statuses = makeScanner().scan()
        let port3 = statuses.first { $0.portNumber == 3 }
        XCTAssertEqual(port3?.connectionActive, false)
        XCTAssertNil(port3?.cable)
        XCTAssertEqual(port3?.headline, "Nothing connected")
    }

    func testEmptyReaderYieldsEmptyScan() {
        let reader = StubReader(nodesByClassName: [:])
        let profiler = StubProfiler(jsonByDataType: [:])
        let scanner = USBConnectionScanner(reader: reader, profiler: profiler, vendors: VendorDatabase())
        XCTAssertTrue(scanner.scan().isEmpty)
    }

    /// Orphaned power/identity entries (keyed to a port number that has no
    /// corresponding `AppleHPMInterface` node — e.g. a stale or mismatched
    /// registry read) must not crash and must not fabricate a phantom port
    /// in the output. Only HPM nodes create ports; power/identity are purely
    /// lookup tables keyed off of them.
    func testOrphanedPowerAndIdentityEntriesDoNotCreatePhantomPorts() {
        let reader = StubReader(nodesByClassName: [
            "AppleHPMInterface": [
                hpmNode(port: 1, connectionActive: true, activeCable: false, superSpeedActive: false,
                        transports: ["CC", "USB2"]),
            ],
            "IOPortFeaturePowerSource": [
                powerSourceNode(port: 99),
            ],
            "IOPortTransportComponentCC": [
                cableIdentityNode(port: 42, vendorID: 0x2C01, vdo: nil, productType: "Passive Cable"),
            ],
        ])
        let profiler = StubProfiler(jsonByDataType: [:])
        let scanner = USBConnectionScanner(reader: reader, profiler: profiler, vendors: VendorDatabase())

        let statuses = scanner.scan()
        XCTAssertEqual(statuses.map(\.portNumber), [1])
        XCTAssertNil(statuses.first?.charger)
        XCTAssertNil(statuses.first?.cable?.eMarker)
    }
}
