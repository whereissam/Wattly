import Foundation
import os
import WattlyKit
import BatteryKit
import USBKit
import WattlyLinkKit

private let logger = Logger(subsystem: BundleIDs.app, category: "PhoneLink")

/// Shares this Mac's battery, adapter and USB-C port data with the Wattly
/// iPhone app on the same network. Off by default; the phone must enter the
/// pairing code shown in Settings.
@MainActor
final class PhoneLink: ObservableObject {
    static let shared = PhoneLink()

    private static let enabledKey = "phoneLinkEnabled"
    private static let codeKey = "phoneLinkCode"

    @Published private(set) var isEnabled: Bool
    @Published private(set) var code: String
    @Published private(set) var lastError: String?

    private let box = SnapshotBox()
    private var server: LinkServer?

    private init() {
        let defaults = UserDefaults.standard
        let saved = defaults.string(forKey: Self.codeKey)
        let initial = (saved?.count == LinkProtocol.codeLength ? saved : nil) ?? LinkProtocol.newCode()
        defaults.set(initial, forKey: Self.codeKey)
        code = initial
        isEnabled = defaults.bool(forKey: Self.enabledKey)
        if isEnabled { startServer() }
    }

    func setEnabled(_ on: Bool) {
        isEnabled = on
        UserDefaults.standard.set(on, forKey: Self.enabledKey)
        if on { startServer() } else { server?.stop(); server = nil }
    }

    /// New code; phones paired with the old one must re-enter it.
    func regenerateCode() {
        code = LinkProtocol.newCode()
        UserDefaults.standard.set(code, forKey: Self.codeKey)
        server?.setCode(code)
    }

    func update(battery: BatteryStatus?, inputWatts: Double?, systemWatts: Double?, ports: [USBPortStatus],
                phones: [ConnectedPhoneBattery]) {
        guard isEnabled else { return }
        box.set(LinkMapper.snapshot(macName: Self.macName, battery: battery, inputWatts: inputWatts,
                                    systemWatts: systemWatts, ports: ports, phones: phones,
                                    phoneToolsInstalled: ConnectedPhoneReader.toolsInstalled, now: Date()))
    }

    /// Reads USB-connected iPhones' own battery reports; only while sharing is on.
    let phoneReader = ConnectedPhoneReader()

    private func startServer() {
        let box = self.box
        let s = server ?? LinkServer(code: code) { box.get() }
        do {
            try s.start(name: Self.macName)
            server = s
            lastError = nil
        } catch {
            lastError = error.localizedDescription
            logger.error("PhoneLink start failed: \(error.localizedDescription, privacy: .public)")
        }
    }

    private static var macName: String { Host.current().localizedName ?? "Mac" }
}

/// Latest snapshot, read from the server's queue and written from the main actor.
private final class SnapshotBox: @unchecked Sendable {
    private let lock = NSLock()
    private var value: LinkSnapshot?
    func set(_ v: LinkSnapshot) { lock.lock(); value = v; lock.unlock() }
    func get() -> LinkSnapshot? { lock.lock(); defer { lock.unlock() }; return value }
}

/// Converts the Mac's IOKit-backed models into the plain link snapshot.
enum LinkMapper {
    static func snapshot(macName: String, battery b: BatteryStatus?, inputWatts: Double?, systemWatts: Double?,
                         ports: [USBPortStatus], phones: [ConnectedPhoneBattery] = [],
                         phoneToolsInstalled: Bool? = nil, now: Date) -> LinkSnapshot {
        let battery = b.map {
            LinkBattery(percent: $0.currentPercent, isCharging: $0.isCharging, isACConnected: $0.isACConnected,
                        voltage: $0.voltage, amperage: $0.amperage, temperatureC: $0.temperature,
                        cycleCount: $0.cycleCount, healthPercent: $0.healthPercent, timeToFullMinutes: $0.timeToFull)
        }
        let adapter: LinkAdapter? = (b?.isACConnected == true) ? LinkAdapter(
            name: b?.adapterName, ratedWatts: b?.adapterWatts, volts: b?.adapterVoltage, amps: b?.adapterAmperage,
            inputWatts: inputWatts.flatMap { $0 > 0 ? $0 : nil }, systemWatts: systemWatts) : nil

        // The USB device tree is not tied to a port (Phase-1 scanner limit). Give it to
        // the active ports that are not a power source — usually exactly one — so the
        // phone can find "its" port without the charger port claiming the iPhone.
        let active = ports.filter(\.connectionActive)
        let treeOwners = Set(active.filter { $0.charger == nil }.map(\.portNumber))

        return LinkSnapshot(macName: macName, timestamp: now, battery: battery, adapter: adapter,
                            ports: ports.map { port(from: $0, includeTree: treeOwners.contains($0.portNumber)) },
                            phones: phones.map(phone), phoneToolsInstalled: phoneToolsInstalled)
    }

    static func phone(_ p: ConnectedPhoneBattery) -> LinkPhone {
        // The link is not encrypted yet, so never send the owner's device name ("Sam's iPhone").
        LinkPhone(name: genericName(p.productType), productType: p.productType, percent: p.percent, isCharging: p.isCharging,
                  externalConnected: p.externalConnected, voltageMillivolts: p.voltageMillivolts,
                  amperageMilliamps: p.amperageMilliamps, powerInMilliwatts: p.powerInMilliwatts,
                  batteryPowerMilliwatts: p.batteryPowerMilliwatts, systemLoadMilliwatts: p.systemLoadMilliwatts,
                  temperatureC: p.temperatureC, cycleCount: p.cycleCount, designCapacityMah: p.designCapacityMah,
                  fullCapacityMah: p.fullCapacityMah, minutesToFull: p.minutesToFull,
                  adapterWatts: p.adapter?.watts, adapterMillivolts: p.adapter?.millivolts,
                  adapterMaxMilliamps: p.adapter?.maxMilliamps, adapterDescription: p.adapter?.description,
                  adapterIsWireless: p.adapter?.isWireless ?? false,
                  adapterOffers: (p.adapter?.offers ?? []).map { LinkPDO(millivolts: $0.voltageMillivolts, milliamps: $0.currentMilliamps) },
                  slowChargingReason: p.slowChargingReason, notChargingReason: p.notChargingReason,
                  secondsThermallyLimited: p.secondsThermallyLimited)
    }

    static func port(from p: USBPortStatus, includeTree: Bool) -> LinkPort {
        let cable = p.cable.map { c in
            LinkCable(maxWatts: c.maxPowerWatts, dataSpeed: c.dataSpeed.displayName, thunderbolt: c.supportsThunderbolt,
                      displayPort: c.supportsDisplayPort, hasEMarker: c.hasEMarker, optical: c.isOptical,
                      vendor: c.eMarker?.vendorName, productType: c.eMarker?.productType,
                      ratedWatts: c.eMarker?.ratedWatts, ratedVolts: c.eMarker?.ratedMaxVolts,
                      ratedAmps: c.eMarker?.ratedCurrentAmps)
        }
        let charger = p.charger.map { ch in
            LinkCharger(reportedWatts: ch.systemReportedWatts,
                        profiles: ch.profiles.map { LinkPDO(millivolts: $0.voltageMillivolts, milliamps: $0.currentMilliamps) },
                        activeIndex: ch.activeProfileIndex)
        }
        var devices: [String] = p.device.map { [$0.name] } ?? []
        if includeTree { devices += flatten(p.deviceTree) }
        let notes = p.diagnostics.map { d in
            LinkNote(severity: { switch d.severity { case .good: .good; case .info: .info; case .warning: .warning } }(),
                     title: d.title, detail: d.detail)
        } + p.trustSignals.map { t in
            LinkNote(severity: t.severity == .warning ? .warning : .info, title: t.title, detail: t.detail)
        }
        return LinkPort(number: p.portNumber, name: p.name, active: p.connectionActive, headline: p.headline,
                        cable: cable, charger: charger, devices: devices, notes: notes)
    }

    static func genericName(_ productType: String?) -> String {
        guard let t = productType else { return "iPhone" }
        if t.hasPrefix("iPad") { return "iPad" }
        if t.hasPrefix("iPod") { return "iPod" }
        return "iPhone"
    }

    private static func flatten(_ tree: [ConnectedDevice]) -> [String] {
        tree.flatMap { [$0.name] + flatten($0.children) }
    }
}
