import Foundation

/// Correlates every USB-C data source (HPM ports, PD power sources, SOP/SOP'
/// identity, Thunderbolt topology, the USB device tree, and the bundled
/// vendor list) into one `[USBPortStatus]` snapshot — one entry per built-in
/// USB-C port, sorted by port number.
///
/// Pure correlation glue: every actual parsing/decoding rule lives in its own
/// unit (`USBRegistryParser`, `USBIdentityParser`, `CableVDODecoder`,
/// `VendorDatabase`, `TrustSignalEngine`, `ChargingDiagnostics`,
/// `HeadlineGenerator`). This type's only job is fetching raw registry/
/// profiler data and stitching those units' outputs together per port.
public struct USBConnectionScanner: Sendable {
    private let reader: IORegistryReading
    private let profiler: SystemProfiling
    private let vendors: VendorDatabase
    private let adapterWatts: Int?

    public init(reader: IORegistryReading = IORegistryReader(),
                profiler: SystemProfiling = SystemProfilerRunner(),
                vendors: VendorDatabase = VendorDatabase(),
                adapterWatts: Int? = nil) {
        self.reader = reader
        self.profiler = profiler
        self.vendors = vendors
        self.adapterWatts = adapterWatts
    }

    public func scan() -> [USBPortStatus] {
        // 1. HPM ports — one raw node per built-in port (USB-C and other
        // AppleHPMInterface-family accessory ports, e.g. MagSafe, share the
        // same registry class). Only "Port-USB-C@N" ports are in scope for
        // this feature, so non-USB-C ports (which would otherwise collide on
        // port number with a same-numbered USB-C port) are filtered out here.
        let hpmPorts = reader.nodes(matching: "AppleHPMInterface")
            .compactMap(USBRegistryParser.parseHPM)
            .filter { $0.name.hasPrefix("Port-USB-C@") }

        // 2. PD power-source profiles, keyed by port.
        let powerByPort = USBRegistryParser.parsePowerSources(
            reader.nodes(matching: "IOPortFeaturePowerSource"))

        // 3. SOP (device) / SOP' (cable e-marker) identity, keyed by port.
        let identityByPort = USBIdentityParser.parse(
            reader.nodes(matching: "IOPortTransportComponentCC"))

        // 4. Thunderbolt link speed by receptacle, and the full USB device
        // tree. `system_profiler` failures degrade to empty/nil gracefully.
        let speedByReceptacle: [Int: String]
        if let thunderboltJSON = profiler.json(dataType: "SPThunderboltDataType") {
            speedByReceptacle = ThunderboltTopologyParser.speedByReceptacle(thunderboltJSON)
        } else {
            speedByReceptacle = [:]
        }
        // Phase-1 simplification (documented in the plan): the device tree
        // isn't correlated to a specific port, so the whole tree is attached
        // to every connected port's `deviceTree` rather than split up.
        let deviceTree: [ConnectedDevice]
        if let usbJSON = profiler.json(dataType: "SPUSBDataType") {
            deviceTree = USBDeviceTreeParser.devices(usbJSON)
        } else {
            deviceTree = []
        }

        let statuses = hpmPorts.map { hpm in
            buildStatus(for: hpm, powerByPort: powerByPort, identityByPort: identityByPort,
                        speedByReceptacle: speedByReceptacle, deviceTree: deviceTree)
        }
        return statuses.sorted { $0.portNumber < $1.portNumber }
    }

    // MARK: - Per-port assembly

    private func buildStatus(
        for hpm: HPMPort,
        powerByPort: [Int: PortPower],
        identityByPort: [Int: PortIdentity],
        speedByReceptacle: [Int: String],
        deviceTree: [ConnectedDevice]
    ) -> USBPortStatus {
        guard hpm.connectionActive else {
            return USBPortStatus(
                portNumber: hpm.portNumber, name: hpm.name, plugOrientation: hpm.plugOrientation,
                connectionActive: false, cable: nil, device: nil, headline: String(localized: "Nothing connected")
            )
        }

        let power = powerByPort[hpm.portNumber]
        let identity = identityByPort[hpm.portNumber]

        // Decoded once and threaded through, rather than re-decoding the same
        // VDO for the e-marker ratings and again for the cable's data speed.
        let decodedVDO = identity?.cableVDO.map(CableVDODecoder.decode)
        let eMarker = makeEMarker(identity: identity, decoded: decodedVDO)
        let cable = makeCable(hpm: hpm, power: power, decoded: decodedVDO, eMarker: eMarker,
                               speedByReceptacle: speedByReceptacle)
        let device = identity?.deviceVID.map { vid in
            ConnectedDevice(name: vendors.name(forVID: vid) ?? "USB Device",
                             vendor: vendors.name(forVID: vid), vendorID: vid)
        }

        // `chargerMaxWatts`/`drawWatts` must come from THIS port's own power
        // evidence only — falling back to the global adapter wattage here
        // would fabricate a charger reading on a data-only port (e.g. a
        // mouse/hub) that happens to share a scan with a charging port
        // elsewhere. No PowerSource node for this port ⇒ no charger verdict.
        let chargerMaxWatts = power?.maxPowerWatts
        let drawWatts = power != nil ? adapterWatts : nil
        let charger = power.map { p in
            ChargerInfo(systemReportedWatts: adapterWatts, profiles: p.profiles,
                        activeProfileIndex: activeProfileIndex(profiles: p.profiles, drawnWatts: adapterWatts))
        }

        let diagnostics = ChargingDiagnostics.diagnostics(
            cableWatts: eMarker?.ratedWatts,
            chargerMaxWatts: chargerMaxWatts,
            drawWatts: drawWatts,
            batteryFull: false
        )
        let trustSignals = TrustSignalEngine.signals(for: eMarker)

        let headline = HeadlineGenerator.headline(
            connectionActive: true,
            cable: cable,
            chargerMaxWatts: chargerMaxWatts,
            hasDisplay: cable.supportsDisplayPort,
            hasThunderbolt: cable.supportsThunderbolt,
            hasDevice: device != nil
        )

        return USBPortStatus(
            portNumber: hpm.portNumber, name: hpm.name, plugOrientation: hpm.plugOrientation,
            connectionActive: true, cable: cable, device: device, headline: headline,
            charger: charger, deviceTree: deviceTree, diagnostics: diagnostics, trustSignals: trustSignals
        )
    }

    private func makeEMarker(identity: PortIdentity?, decoded: DecodedCableVDO?) -> CableEMarker? {
        guard let identity, let vendorID = identity.cableVID else { return nil }
        let productID = identity.cablePID ?? 0
        return CableEMarker(
            vendorID: vendorID,
            productID: productID,
            vendorName: vendors.name(forVID: vendorID),
            productType: identity.cableProductType,
            rawVDO: identity.cableVDO,
            ratedCurrentAmps: decoded?.currentAmps,
            ratedMaxVolts: decoded?.maxVolts,
            ratedWatts: decoded?.watts,
            isActive: decoded?.isActive ?? false
        )
    }

    private func makeCable(
        hpm: HPMPort,
        power: PortPower?,
        decoded: DecodedCableVDO?,
        eMarker: CableEMarker?,
        speedByReceptacle: [Int: String]
    ) -> CableCapability {
        let supportsThunderbolt = hpm.transports.contains("CIO")
        let supportsDisplayPort = hpm.transports.contains("DisplayPort")

        // Baseline from transports/flags: USB3 in the supported set + an
        // active SuperSpeed link implies at least 5 Gbps; anything else
        // (no USB3, or USB3 present but not negotiated) falls back to plain
        // USB 2.0 — the HPM node carries no finer Gen1/Gen2 signal than this.
        var dataSpeed: DataSpeed = (hpm.transports.contains("USB3") && hpm.superSpeedActive)
            ? .usb5Gbps : .usb2

        // Thunderbolt-capable ports refine the baseline using the receptacle's
        // reported link speed (Phase-1 simplification, per the plan: the
        // receptacle number is treated as the built-in port number).
        if supportsThunderbolt {
            dataSpeed = thunderboltSpeed(from: speedByReceptacle[hpm.portNumber]) ?? .thunderbolt40
        }

        // The decoded e-marker Cable VDO is the most authoritative source
        // when present — it overrides both of the above.
        if let decoded {
            dataSpeed = decoded.dataSpeed
        }

        return CableCapability(
            maxPowerWatts: power?.maxPowerWatts,
            pdProfiles: power?.profiles ?? [],
            dataSpeed: dataSpeed,
            supportsThunderbolt: supportsThunderbolt,
            supportsDisplayPort: supportsDisplayPort,
            hasEMarker: hpm.hasEMarker,
            isOptical: hpm.isOptical,
            eMarker: eMarker
        )
    }

    private func thunderboltSpeed(from receptacleSpeed: String?) -> DataSpeed? {
        guard let receptacleSpeed else { return nil }
        if receptacleSpeed.contains("120") { return .thunderbolt120 }
        if receptacleSpeed.contains("80") { return .usb4Gen4_80 }
        if receptacleSpeed.contains("40") { return .thunderbolt40 }
        return nil
    }

    /// Index of the highest-wattage profile whose watts don't exceed the
    /// drawn wattage — a best-effort guess at which PD profile is "active",
    /// since nothing in these sources reports the negotiated contract
    /// directly. `nil` when there's no drawn-wattage figure to compare against.
    private func activeProfileIndex(profiles: [PowerProfile], drawnWatts: Int?) -> Int? {
        guard let drawnWatts else { return nil }
        var bestIndex: Int?
        var bestWatts = -1
        for (index, profile) in profiles.enumerated() where profile.watts <= drawnWatts {
            if profile.watts > bestWatts {
                bestWatts = profile.watts
                bestIndex = index
            }
        }
        return bestIndex
    }
}
