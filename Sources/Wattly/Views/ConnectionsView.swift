import SwiftUI
import USBKit

/// Connections tab — plain-English answer to "what can this cable/charger/device do?"
/// for every built-in USB-C port. Entirely read-only and unprivileged: the data comes
/// from the IORegistry and `system_profiler`, never the helper.
struct ConnectionsView: View {
    @ObservedObject var viewModel: AppViewModel
    @AppStorage("usbShowTechnicalDetails") private var showTechnicalDetails = false

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                headerSection

                if viewModel.connections.isEmpty {
                    unavailableCard
                } else {
                    ForEach(viewModel.connections) { port in
                        PortCard(port: port, showTechnicalDetails: showTechnicalDetails)
                    }
                }
            }
            .padding(24)
        }
        .navigationTitle("Connections")
        .onAppear { viewModel.refreshConnections() }
    }

    // MARK: - Header

    private var headerSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            SectionRow(Image(systemName: "cable.connector"), "USB-C Ports",
                       tooltip: "What each port, cable, charger, and device can actually do. Everything is read from your Mac's USB-C controller — nothing is changed.") {
                Button {
                    viewModel.refreshConnections()
                } label: {
                    HStack(spacing: 4) {
                        Image(lucide: Lucide.refreshCw, pointSize: 11)
                        Text("Refresh")
                    }
                }
                .buttonStyle(.capsuleSmall)
            }

            SectionToggleRow(Image(lucide: Lucide.fileText), "Show technical details",
                             tooltip: "Reveals the raw values behind each verdict: vendor/product IDs, the cable's e-marker VDO, and the port's transports.",
                             isOn: $showTechnicalDetails)
        }
    }

    private var unavailableCard: some View {
        GroupedCard {
            VStack(alignment: .leading, spacing: 6) {
                Text("Cable details aren't available on this Mac.")
                    .scaledFont(.callout, weight: .medium)
                Text("Wattly reads port, cable, and charger details from the USB-C controller in Apple silicon Macs. Intel and older models don't publish them, so there's nothing to show here.")
                    .scaledFont(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }
}

// MARK: - Port Card

private struct PortCard: View {
    let port: USBPortStatus
    let showTechnicalDetails: Bool

    var body: some View {
        GroupedCard {
            header

            if port.connectionActive {
                if !port.diagnostics.isEmpty {
                    diagnosticsSection
                }
                if !warningSignals.isEmpty {
                    trustBanner
                }
                cableSection
                if let charger = port.charger {
                    chargerSection(charger)
                }
                if !port.deviceTree.isEmpty {
                    deviceSection
                }
                if !infoSignals.isEmpty {
                    infoSignalsSection
                }
            } else {
                Text("Nothing connected.")
                    .scaledFont(.caption)
                    .foregroundStyle(.secondary)
            }

            if showTechnicalDetails {
                technicalSection
            }
        }
    }

    // MARK: Header

    private var header: some View {
        HStack(alignment: .top, spacing: 8) {
            VStack(alignment: .leading, spacing: 3) {
                Text("Port \(port.portNumber)")
                    .scaledFont(.caption2, weight: .semibold)
                    .foregroundStyle(.secondary)
                    .textCase(.uppercase)
                Text(port.headline)
                    .scaledFont(.callout, weight: .semibold)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer()
            StatusDot(color: port.connectionActive ? .green : .gray)
                .padding(.top, 4)
        }
    }

    // MARK: Diagnostics

    private var diagnosticsSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            ForEach(port.diagnostics) { diagnostic in
                finding(icon: icon(for: diagnostic.severity),
                        tint: tint(for: diagnostic.severity),
                        title: diagnostic.title,
                        detail: diagnostic.detail)
            }
        }
    }

    // MARK: Trust signals

    private var trustBanner: some View {
        VStack(alignment: .leading, spacing: 8) {
            ForEach(warningSignals) { signal in
                finding(icon: "exclamationmark.triangle.fill",
                        tint: .orange,
                        title: signal.title,
                        detail: signal.detail)
            }
        }
        .padding(10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color.orange.opacity(0.12), in: RoundedRectangle(cornerRadius: 10))
    }

    private var infoSignalsSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            ForEach(infoSignals) { signal in
                finding(icon: "info.circle.fill",
                        tint: .secondary,
                        title: signal.title,
                        detail: signal.detail)
            }
        }
    }

    // MARK: Cable

    @ViewBuilder
    private var cableSection: some View {
        let lines = CapabilitySummarizer.summarize(port.cable)

        if port.cable != nil {
            VStack(alignment: .leading, spacing: 6) {
                subheading("Cable")

                if lines.isEmpty {
                    Text("This cable's capabilities couldn't be read.")
                        .scaledFont(.caption)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                } else {
                    ForEach(lines, id: \.self) { line in
                        bullet(line)
                    }
                }

                // The summarizer names the manufacturer only when the e-marker
                // reports a registered vendor; the "unregistered" case is stated
                // here so a cable chip is never silently attributed to nobody.
                if let eMarker = port.cable?.eMarker, eMarker.vendorName == nil {
                    bullet("Manufacturer: Unregistered — its vendor ID isn't in the USB-IF list.")
                }
            }
        }
    }

    // MARK: Charger

    private func chargerSection(_ charger: ChargerInfo) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            subheading("Charger power levels")

            if let watts = charger.systemReportedWatts {
                Text("Your Mac is drawing about \(watts) W right now.")
                    .scaledFont(.caption)
                    .foregroundStyle(.secondary)
            }

            if charger.profiles.isEmpty {
                Text("This charger didn't report any power levels.")
                    .scaledFont(.caption)
                    .foregroundStyle(.secondary)
            } else {
                ForEach(Array(charger.profiles.enumerated()), id: \.offset) { index, profile in
                    let isActive = index == charger.activeProfileIndex
                    HStack(spacing: 6) {
                        Text(label(for: profile))
                            .scaledFont(.caption, weight: isActive ? .semibold : .regular, monospacedDigit: true)
                        if isActive {
                            Text("in use")
                                .scaledFont(.caption2, weight: .medium)
                                .foregroundStyle(.green)
                        }
                    }
                }
            }
        }
    }

    private func label(for profile: PowerProfile) -> String {
        let volts = Double(profile.voltageMillivolts) / 1000
        let amps = Double(profile.currentMilliamps) / 1000
        return "\(format(volts, decimals: volts == volts.rounded() ? 0 : 1)) V · "
            + "\(format(amps, decimals: amps == amps.rounded() ? 0 : 2)) A · \(profile.watts) W"
    }

    private func format(_ value: Double, decimals: Int) -> String {
        String(format: "%.\(decimals)f", value)
    }

    // MARK: Devices

    private var deviceSection: some View {
        VStack(alignment: .leading, spacing: 6) {
            subheading("Connected devices")
            DeviceTreeRows(devices: port.deviceTree)
        }
    }

    // MARK: Technical details

    private var technicalSection: some View {
        VStack(alignment: .leading, spacing: 4) {
            subheading("Technical details")

            technicalRow("Port name", port.name)
            technicalRow("Connection", port.connectionActive ? "active" : "idle")
            technicalRow("Plug orientation", "\(port.plugOrientation)")

            if let cable = port.cable {
                technicalRow("Data speed", cable.dataSpeed.displayName)
                technicalRow("Transports", transports(cable))
                technicalRow("E-marker chip", cable.hasEMarker ? "present" : "absent")
                if cable.isOptical {
                    technicalRow("Optical cable", "yes")
                }
                if let watts = cable.maxPowerWatts {
                    technicalRow("Port max power", "\(watts) W")
                }
                if let eMarker = cable.eMarker {
                    technicalRow("Cable VID", hex(eMarker.vendorID, digits: 4))
                    technicalRow("Cable PID", hex(eMarker.productID, digits: 4))
                    if let productType = eMarker.productType {
                        technicalRow("Cable product type", productType)
                    }
                    if let raw = eMarker.rawVDO {
                        technicalRow("Cable VDO", hex(Int(raw), digits: 8))
                    }
                    technicalRow("Cable termination", eMarker.isActive ? "active" : "passive")
                }
            }

            if let vendorID = port.device?.vendorID {
                technicalRow("Device VID", hex(vendorID, digits: 4))
            }
        }
    }

    private func technicalRow(_ label: String, _ value: String) -> some View {
        HStack(alignment: .top, spacing: 8) {
            Text(localized: label)
                .scaledFont(.caption2)
                .foregroundStyle(.secondary)
                .frame(width: 130, alignment: .leading)
            Text(value)
                .scaledFont(.caption2, monospacedDigit: true)
                .textSelection(.enabled)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private func transports(_ cable: CableCapability) -> String {
        var parts: [String] = []
        if cable.supportsThunderbolt { parts.append("Thunderbolt (CIO)") }
        if cable.supportsDisplayPort { parts.append("DisplayPort") }
        return parts.isEmpty ? "USB data only" : parts.joined(separator: ", ")
    }

    private func hex(_ value: Int, digits: Int) -> String {
        String(format: "0x%0\(digits)X", value)
    }

    // MARK: Shared pieces

    private func subheading(_ text: String) -> some View {
        Text(localized: text)
            .scaledFont(.caption2, weight: .semibold)
            .foregroundStyle(.secondary)
            .textCase(.uppercase)
    }

    private func bullet(_ text: String) -> some View {
        HStack(alignment: .top, spacing: 6) {
            Image(systemName: "circle.fill")
                .scaledFont(size: 4)
                .foregroundStyle(.tertiary)
                .padding(.top, 5)
            Text(localized: text)
                .scaledFont(.caption)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private func finding(icon: String, tint: Color, title: String, detail: String) -> some View {
        HStack(alignment: .top, spacing: 6) {
            Image(systemName: icon)
                .scaledFont(.caption)
                .foregroundStyle(tint)
                .padding(.top, 1)
            VStack(alignment: .leading, spacing: 2) {
                Text(localized: title)
                    .scaledFont(.caption, weight: .medium)
                    .fixedSize(horizontal: false, vertical: true)
                Text(localized: detail)
                    .scaledFont(.caption2)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    private var warningSignals: [TrustSignal] {
        port.trustSignals.filter { signal in
            switch signal.severity {
            case .warning: return true
            case .info: return false
            }
        }
    }

    private var infoSignals: [TrustSignal] {
        port.trustSignals.filter { signal in
            switch signal.severity {
            case .info: return true
            case .warning: return false
            }
        }
    }

    private func icon(for severity: Diagnostic.Severity) -> String {
        switch severity {
        case .good: return "checkmark.circle.fill"
        case .info: return "info.circle.fill"
        case .warning: return "exclamationmark.triangle.fill"
        }
    }

    private func tint(for severity: Diagnostic.Severity) -> Color {
        switch severity {
        case .good: return .green
        case .info: return Brand.accent
        case .warning: return .orange
        }
    }
}

// MARK: - Device tree

/// Renders the USB device chain hanging off a port, indenting each hub level.
private struct DeviceTreeRows: View {
    let devices: [ConnectedDevice]
    var depth: Int = 0

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            ForEach(Array(devices.enumerated()), id: \.offset) { _, device in
                VStack(alignment: .leading, spacing: 4) {
                    HStack(alignment: .firstTextBaseline, spacing: 6) {
                        Image(systemName: device.children.isEmpty ? "circle.fill" : "square.stack.3d.down.right.fill")
                            .scaledFont(size: device.children.isEmpty ? 4 : 9)
                            .foregroundStyle(.tertiary)
                        Text(device.name)
                            .scaledFont(.caption, weight: .medium)
                        if let detail = detail(for: device) {
                            Text(verbatim: detail)
                                .scaledFont(.caption2)
                                .foregroundStyle(.secondary)
                        }
                    }

                    if !device.children.isEmpty {
                        DeviceTreeRows(devices: device.children, depth: depth + 1)
                    }
                }
                .padding(.leading, CGFloat(depth) * 12)
            }
        }
    }

    private func detail(for device: ConnectedDevice) -> String? {
        var parts: [String] = []
        if let maker = device.manufacturer ?? device.vendor { parts.append(maker) }
        if let speed = device.negotiatedSpeed { parts.append(speed) }
        return parts.isEmpty ? nil : "— " + parts.joined(separator: " · ")
    }
}
