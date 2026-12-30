import XCTest
@testable import WattlyLinkKit

final class LinkProtocolTests: XCTestCase {
    private func snapshot(devices: [String] = []) -> LinkSnapshot {
        LinkSnapshot(
            macName: "Studio", timestamp: Date(timeIntervalSince1970: 1_800_000_000),
            battery: LinkBattery(percent: 64, isCharging: true, isACConnected: true, voltage: 12.5, amperage: 2000,
                                 temperatureC: 31, cycleCount: 120, healthPercent: 93.4, timeToFullMinutes: 40),
            adapter: LinkAdapter(name: "96W USB-C Power Adapter", ratedWatts: 96, volts: 20, amps: 4.7, inputWatts: 61, systemWatts: 35),
            ports: [LinkPort(number: 1, name: "Port-USB-C@1", active: true, headline: "USB device",
                             cable: LinkCable(maxWatts: 60, dataSpeed: "USB 2.0 (480 Mbps)", thunderbolt: false, displayPort: false,
                                              hasEMarker: false, optical: false, vendor: nil, productType: nil,
                                              ratedWatts: nil, ratedVolts: nil, ratedAmps: nil),
                             charger: nil, devices: devices, notes: [])])
    }

    func testRequestRoundTrip() {
        XCTAssertEqual(LinkProtocol.parseRequest(LinkProtocol.request(code: "012345")), "012345")
    }

    func testMalformedRequestsAreRejected() {
        XCTAssertNil(LinkProtocol.parseRequest(Data("GET / HTTP/1.1\r\n".utf8)))
        XCTAssertNil(LinkProtocol.parseRequest(Data("WATTLY1 12ab56\n".utf8)))
        XCTAssertNil(LinkProtocol.parseRequest(Data("WATTLY1 1234567\n".utf8)))
        XCTAssertNil(LinkProtocol.parseRequest(Data(repeating: 0x41, count: 500)))
    }

    func testCorrectCodeReturnsSnapshot() {
        let reply = LinkProtocol.reply(to: LinkProtocol.request(code: "111111"), expectedCode: "111111") { self.snapshot() }
        XCTAssertEqual(try LinkProtocol.decodeReply(reply).get(), snapshot())
    }

    func testWrongCodeIsReportedAndLeaksNothing() {
        let reply = LinkProtocol.reply(to: LinkProtocol.request(code: "222222"), expectedCode: "111111") { self.snapshot() }
        XCTAssertFalse(String(decoding: reply, as: UTF8.self).contains("Studio"))
        guard case .failure(.wrongCode) = LinkProtocol.decodeReply(reply) else { return XCTFail("expected wrongCode") }
    }

    func testNotReady() {
        let reply = LinkProtocol.reply(to: LinkProtocol.request(code: "111111"), expectedCode: "111111") { nil }
        guard case .failure(.server("not-ready")) = LinkProtocol.decodeReply(reply) else { return XCTFail() }
    }

    func testNewCodeIsSixDigits() {
        for _ in 0..<50 { XCTAssertNotNil(LinkProtocol.parseRequest(LinkProtocol.request(code: LinkProtocol.newCode()))) }
    }

    func testPhonePortFindsTheIPhone() {
        XCTAssertNil(snapshot(devices: ["Magic Keyboard"]).phonePort)
        XCTAssertEqual(snapshot(devices: ["USB2.0 Hub", "iPhone"]).phonePort?.number, 1)
    }

    func testBatteryWatts() {
        XCTAssertEqual(snapshot().battery!.watts, 25, accuracy: 1e-9)
    }
}
