import XCTest
@testable import WattlyLinkKit

final class LinkProtocolTests: XCTestCase {
    private var limiter = AttemptLimiter()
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
        let reply = LinkProtocol.reply(to: LinkProtocol.request(code: "111111"), expectedCode: "111111", limiter: &limiter) { self.snapshot() }
        XCTAssertEqual(try LinkProtocol.decodeReply(reply).get(), snapshot())
    }

    func testWrongCodeIsReportedAndLeaksNothing() {
        let reply = LinkProtocol.reply(to: LinkProtocol.request(code: "222222"), expectedCode: "111111", limiter: &limiter) { self.snapshot() }
        XCTAssertFalse(String(decoding: reply, as: UTF8.self).contains("Studio"))
        guard case .failure(.wrongCode) = LinkProtocol.decodeReply(reply) else { return XCTFail("expected wrongCode") }
    }

    func testNotReady() {
        let reply = LinkProtocol.reply(to: LinkProtocol.request(code: "111111"), expectedCode: "111111", limiter: &limiter) { nil }
        guard case .failure(.server("not-ready")) = LinkProtocol.decodeReply(reply) else { return XCTFail() }
    }

    func testNewCodeIsSixDigits() {
        for _ in 0..<50 { XCTAssertNotNil(LinkProtocol.parseRequest(LinkProtocol.request(code: LinkProtocol.newCode()))) }
    }

    func testPhonePortFindsTheIPhone() {
        XCTAssertNil(snapshot(devices: ["Magic Keyboard"]).phonePort)
        XCTAssertEqual(snapshot(devices: ["USB2.0 Hub", "iPhone"]).phonePort?.number, 1)
    }

    func testSnapshotWithoutPhonesStillDecodes() throws {
        // A snapshot from a Mac built before `phones` existed.
        var json = try JSONSerialization.jsonObject(with: LinkProtocol.encoder.encode(snapshot())) as! [String: Any]
        json["phones"] = nil
        json["phoneToolsInstalled"] = nil
        let data = try JSONSerialization.data(withJSONObject: json)
        XCTAssertNil(try LinkProtocol.decoder.decode(LinkSnapshot.self, from: data).phones)
    }

    func testPhoneWattsAndHealth() {
        let p = LinkPhone(name: "P", productType: nil, percent: 56, isCharging: true, externalConnected: true,
                          voltageMillivolts: 4000, amperageMilliamps: 2500, powerInMilliwatts: 13107,
                          batteryPowerMilliwatts: nil, systemLoadMilliwatts: 4265, temperatureC: nil, cycleCount: 512,
                          designCapacityMah: 4000, fullCapacityMah: 3600, minutesToFull: nil, adapterWatts: 15,
                          adapterMillivolts: 5000, adapterMaxMilliamps: 3000, adapterDescription: nil,
                          adapterIsWireless: false, adapterOffers: [], slowChargingReason: 0, notChargingReason: 0,
                          secondsThermallyLimited: 0)
        XCTAssertEqual(p.batteryWatts, 10, accuracy: 1e-9)
        XCTAssertEqual(p.chargerWatts!, 13.107, accuracy: 1e-9)
        XCTAssertEqual(p.healthPercent!, 90, accuracy: 1e-9)
    }

    func testBatteryWatts() {
        XCTAssertEqual(snapshot().battery!.watts, 25, accuracy: 1e-9)
    }

    func testLockoutAfterRepeatedWrongCodes() {
        var l = AttemptLimiter()
        let t = Date(timeIntervalSince1970: 0)
        let wrong = LinkProtocol.request(code: "000000"), right = LinkProtocol.request(code: "111111")
        for _ in 0..<AttemptLimiter.freeAttempts {
            _ = LinkProtocol.reply(to: wrong, expectedCode: "111111", limiter: &l, now: t) { self.snapshot() }
        }
        // Locked: even the right code is refused without being checked.
        let locked = LinkProtocol.reply(to: right, expectedCode: "111111", limiter: &l, now: t.addingTimeInterval(1)) { self.snapshot() }
        guard case .failure(.locked) = LinkProtocol.decodeReply(locked) else { return XCTFail("expected locked") }
        // After the lockout the right code works but does not wipe the failures.
        let ok = LinkProtocol.reply(to: right, expectedCode: "111111", limiter: &l, now: t.addingTimeInterval(6)) { self.snapshot() }
        XCTAssertNoThrow(try LinkProtocol.decodeReply(ok).get())
        XCTAssertGreaterThan(l.failures, 4.9)
    }

    func testLockoutDoublesAndIsCapped() {
        var l = AttemptLimiter()
        let t = Date(timeIntervalSince1970: 0)
        for _ in 0..<AttemptLimiter.freeAttempts { l.recordFailure(at: t) }
        XCTAssertEqual(l.lockedUntil, t.addingTimeInterval(5))
        l.recordFailure(at: t)
        XCTAssertEqual(l.lockedUntil, t.addingTimeInterval(10))
        for _ in 0..<40 { l.recordFailure(at: t) }
        XCTAssertEqual(l.lockedUntil, t.addingTimeInterval(AttemptLimiter.maxLockout))
    }

    func testMalformedRequestCountsAsFailure() {
        var l = AttemptLimiter()
        _ = LinkProtocol.reply(to: Data("GET /\n".utf8), expectedCode: "111111", limiter: &l) { nil }
        XCTAssertEqual(l.failures, 1)
    }

    func testPhonePollingCannotLaunderGuesses() {
        var l = AttemptLimiter()
        var t = Date(timeIntervalSince1970: 0)
        let wrong = LinkProtocol.request(code: "000000"), right = LinkProtocol.request(code: "111111")
        var guesses = 0
        // Phone polls with the right code every 3 s; attacker guesses between polls for an hour.
        for _ in 0..<1200 {
            _ = LinkProtocol.reply(to: right, expectedCode: "111111", limiter: &l, now: t) { self.snapshot() }
            if !l.isLocked(at: t) {
                _ = LinkProtocol.reply(to: wrong, expectedCode: "111111", limiter: &l, now: t) { nil }
                guesses += 1
            }
            t.addTimeInterval(3)
        }
        XCTAssertLessThan(guesses, 30)
    }

    func testFailuresFadeWithTimeAndResetOnNewCode() {
        var l = AttemptLimiter()
        let t = Date(timeIntervalSince1970: 0)
        for _ in 0..<3 { l.recordFailure(at: t) }
        l.recordFailure(at: t.addingTimeInterval(AttemptLimiter.forgiveInterval * 2))
        XCTAssertEqual(l.failures, 2, accuracy: 1e-9)
        l.reset()
        XCTAssertEqual(l.failures, 0)
        XCTAssertFalse(l.isLocked(at: t))
    }
}
