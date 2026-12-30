import SwiftUI
import WattlyLinkKit

struct MacListView: View {
    @ObservedObject var link: MacLinkModel
    @State private var codePeer: LinkPeer?
    @State private var codeText = ""
    @State private var openPeer: LinkPeer?

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 12) {
                    CardBox(title: "Exact numbers from your Mac") {
                        Text(Device.text("Plug your iPhone into a Mac running Wattly. The Mac reads the real charging power, the USB-C cable's chip and the charger, and shows them here.", "Plug your iPad into a Mac running Wattly. The Mac reads the real charging power, the USB-C cable's chip and the charger, and shows them here."))
                            .font(.subheadline).foregroundStyle(Palette.dim)
                        Text("On the Mac: Wattly › Settings › General › iPhone App › Share with iPhone.")
                            .font(.subheadline.weight(.medium))
                    }
                    if link.peers.isEmpty {
                        HStack(spacing: 10) {
                            ProgressView()
                            Text("Looking for Macs on this Wi-Fi…").foregroundStyle(Palette.dim)
                        }
                        .frame(maxWidth: .infinity).padding(24)
                    }
                    ForEach(link.peers) { peer in
                        Button { open(peer) } label: {
                            HStack {
                                Image(systemName: "laptopcomputer").font(.title2).foregroundStyle(Palette.lime)
                                Text(verbatim: peer.name).font(.headline)
                                Spacer()
                                Image(systemName: link.code(for: peer) == nil ? "lock" : "chevron.right").foregroundStyle(Palette.dim)
                            }
                            .padding(16)
                            .background(Palette.card, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(16)
                .readableWidth()
            }
            .background(Palette.bg)
            .navigationTitle("Mac")
            .navigationDestination(item: $openPeer) { peer in
                MacDetailView(link: link, peer: peer) { codePeer = peer; codeText = "" }
            }
            .alert("Pairing code", isPresented: Binding(get: { codePeer != nil }, set: { if !$0 { codePeer = nil } })) {
                TextField("6 digits", text: $codeText).keyboardType(.numberPad)
                Button("Connect") {
                    if let p = codePeer, codeText.count == 6 {
                        link.setCode(codeText, for: p)
                        openPeer = p
                    }
                    codePeer = nil
                }
                Button("Cancel", role: .cancel) { codePeer = nil }
            } message: {
                Text("Shown on the Mac in Wattly › Settings › General › iPhone App.")
            }
        }
    }

    private func open(_ peer: LinkPeer) {
        if link.code(for: peer) == nil { codeText = ""; codePeer = peer } else { link.activePeerName = peer.name; openPeer = peer }
    }
}

struct MacDetailView: View {
    @ObservedObject var link: MacLinkModel
    let peer: LinkPeer
    let askCode: () -> Void
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        ScrollView {
            VStack(spacing: 12) {
                statusBanner
                if let s = link.snapshot, s.macName == peer.name {
                    ForEach(Array((s.phones ?? []).enumerated()), id: \.offset) { PhoneBatteryCard(phone: $0.element, mac: nil) }
                    if s.phoneToolsInstalled == false { ToolsMissingCard() }
                    if let port = s.phonePort { PortCard(port: port, highlight: true) }
                    macPower(s)
                    ForEach(s.ports.filter { $0.active && $0.number != s.phonePort?.number }) { PortCard(port: $0, highlight: false) }
                    let idle = s.ports.filter { !$0.active }.count
                    if idle > 0 { Text("\(idle) empty USB-C ports").font(.footnote).foregroundStyle(Palette.dim) }
                }
            }
            .padding(16)
            .readableWidth()
        }
        .background(Palette.bg)
        .navigationTitle(Text(verbatim: peer.name))
        .navigationBarTitleDisplayMode(.inline)
        .onAppear { link.activePeerName = peer.name }
        .onChange(of: link.status) { _, new in
            if new == .wrongCode { dismiss(); askCode() }
        }
    }

    @ViewBuilder private var statusBanner: some View {
        switch link.status {
        case .loading where link.snapshot == nil:
            ProgressView().padding(24)
        case .unreachable:
            CardBox { Label("Can't reach this Mac. Is it awake and on the same Wi-Fi?", systemImage: "wifi.exclamationmark").foregroundStyle(Palette.amber) }
        case .locked:
            CardBox { Label("Too many wrong codes. This Mac is refusing connections for a while.", systemImage: "lock.trianglebadge.exclamationmark").foregroundStyle(Palette.amber) }
        case .badReply:
            CardBox { Label("This Mac runs a different Wattly version. Update both apps.", systemImage: "exclamationmark.triangle").foregroundStyle(Palette.amber) }
        default:
            EmptyView()
        }
    }

    private func macPower(_ s: LinkSnapshot) -> some View {
        CardBox(title: "Mac") {
            if let b = s.battery {
                KV(label: "Battery", value: "\(b.percent)% · " + (b.isCharging ? String(localized: "Charging") : b.isACConnected ? String(localized: "Plugged in") : String(localized: "On battery")))
                KV(label: "Into battery", value: Fmt.watts(b.watts))
                KV(label: "Health", value: String(format: "%.0f%% · ", b.healthPercent) + String(localized: "\(b.cycleCount) cycles"))
                if let t = b.timeToFullMinutes, b.isCharging, t > 0 { KV(label: "Time to full", value: Fmt.minutes(Double(t))) }
            }
            if let a = s.adapter {
                KV(label: "Charger", value: [a.name, a.ratedWatts.map { Fmt.watts($0) }].compactMap { $0 }.joined(separator: " · "))
                if let w = a.inputWatts { KV(label: "Drawing from charger", value: Fmt.watts(w)) }
                if let w = a.systemWatts { KV(label: "Mac is using", value: Fmt.watts(w)) }
            }
        }
    }
}

struct PortCard: View {
    let port: LinkPort
    let highlight: Bool

    var body: some View {
        CardBox(title: highlight ? Device.text("Your iPhone's cable", "Your iPad's cable") : nil) {
            HStack(alignment: .firstTextBaseline) {
                Image(systemName: highlight ? "iphone" : "cable.connector").foregroundStyle(highlight ? Palette.lime : Palette.sky)
                VStack(alignment: .leading, spacing: 2) {
                    Text(verbatim: port.headline).font(.headline)
                    Text(verbatim: portLabel).font(.caption).foregroundStyle(Palette.dim)
                }
                Spacer(minLength: 0)
            }
            if let c = port.cable {
                KV(label: "Data speed", value: c.dataSpeed)
                if let w = c.ratedWatts {
                    KV(label: "Cable rating", value: "\(w) W" + (c.ratedVolts.map { " · \($0) V" } ?? "") + (c.ratedAmps.map { " · \($0) A" } ?? ""))
                } else {
                    KV(label: "Cable rating", value: c.hasEMarker ? "—" : String(localized: "No chip: up to 60 W (3 A)"))
                }
                if let v = c.vendor ?? c.productType { KV(label: "Cable maker", value: v) }
                let features = [c.thunderbolt ? "Thunderbolt" : nil, c.displayPort ? "DisplayPort" : nil, c.optical ? "Optical" : nil].compactMap { $0 }
                if !features.isEmpty { KV(label: "Supports", value: features.joined(separator: ", ")) }
            }
            if let ch = port.charger, !ch.profiles.isEmpty {
                Text("Charger offers").font(.caption).foregroundStyle(Palette.dim)
                FlowRow(items: ch.profiles.enumerated().map { i, p in
                    (String(format: "%.0fV %.1fA", Double(p.millivolts) / 1000, Double(p.milliamps) / 1000), i == ch.activeIndex)
                })
            }
            let devices = PortCard.readableDevices(port.devices)
            if !devices.isEmpty { KV(label: "Devices", value: devices.joined(separator: ", ")) }
            ForEach(Array(port.notes.enumerated()), id: \.offset) { _, n in
                HStack(alignment: .top, spacing: 8) {
                    Circle().fill(color(n.severity)).frame(width: 8, height: 8).padding(.top, 6)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(verbatim: n.title).font(.subheadline.weight(.semibold))
                        Text(verbatim: n.detail).font(.footnote).foregroundStyle(Palette.dim)
                    }
                }
            }
        }
        .overlay(RoundedRectangle(cornerRadius: 20).stroke(highlight ? Palette.lime.opacity(0.6) : .clear, lineWidth: 1.5))
    }

    /// Device-tree names minus internal controllers ("USB31Bus", "…Root Hub") and repeats.
    static func readableDevices(_ names: [String]) -> [String] {
        var seen = Set<String>()
        return names.filter { n in
            let t = n.trimmingCharacters(in: .whitespaces)
            guard !t.isEmpty, !t.hasSuffix("Bus"), !t.lowercased().contains("root hub"),
                  !t.lowercased().contains("host controller") else { return false }
            return seen.insert(t).inserted
        }
    }

    private var portLabel: String {
        port.name.replacingOccurrences(of: "Port-USB-C@", with: "USB-C ")
    }

    private func color(_ s: LinkNote.Severity) -> Color {
        switch s { case .good: Palette.lime; case .info: Palette.sky; case .warning: Palette.amber }
    }
}

/// PD profile chips; the active one is highlighted.
struct FlowRow: View {
    let items: [(String, Bool)]
    var body: some View {
        ViewThatFits {
            HStack(spacing: 6) { chips }
            VStack(alignment: .leading, spacing: 6) { chips }
        }
    }
    @ViewBuilder private var chips: some View {
        ForEach(Array(items.enumerated()), id: \.offset) { _, item in
            Text(verbatim: item.0).font(.caption.monospacedDigit())
                .padding(.horizontal, 8).padding(.vertical, 4)
                .background(item.1 ? Palette.lime : Palette.cardHigh, in: Capsule())
                .foregroundStyle(item.1 ? .black : .primary)
        }
    }
}

/// A phone's battery as the Mac measured it over USB.
struct PhoneBatteryCard: View {
    let phone: LinkPhone
    /// Shown as the source when the card is on the iPhone tab.
    let mac: String?

    var body: some View {
        CardBox(title: "Measured over USB") {
            HStack(alignment: .firstTextBaseline) {
                Image(systemName: "iphone").foregroundStyle(Palette.lime)
                Text(verbatim: phone.name).font(.headline)
                Spacer()
                Text(verbatim: "\(phone.percent)%").font(.headline.monospacedDigit())
            }
            // Three tiles side by side when they fit, otherwise one row each.
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 8) {
                    stat("From charger", phone.chargerWatts)
                    stat("Into battery", phone.batteryWatts)
                    stat("Phone uses", phone.phoneUseWatts)
                }
                VStack(spacing: 6) {
                    statRow("From charger", phone.chargerWatts, highlight: true)
                    statRow("Into battery", phone.batteryWatts, highlight: false)
                    statRow("Phone uses", phone.phoneUseWatts, highlight: false)
                }
            }
            KV(label: "Battery", value: String(format: "%.2f V · %.2f A", Double(phone.voltageMillivolts) / 1000, Double(phone.amperageMilliamps) / 1000))
            if let w = phone.adapterWatts {
                let detail = [phone.adapterMillivolts.map { String(format: "%.0f V", Double($0) / 1000) },
                              phone.adapterMaxMilliamps.map { String(format: "%.1f A", Double($0) / 1000) }].compactMap { $0 }
                KV(label: "Charger negotiated", value: "\(w) W" + (detail.isEmpty ? "" : " (" + detail.joined(separator: " × ") + ")"))
            }
            if let h = phone.healthPercent {
                KV(label: "Health", value: String(format: "%.0f%% · ", h) + String(localized: "\(phone.cycleCount ?? 0) cycles"))
            }
            if let t = phone.temperatureC { KV(label: "Temperature", value: String(format: "%.1f °C", t)) }
            if let m = phone.minutesToFull { KV(label: "Time to full", value: Fmt.minutes(Double(m))) }
            if phone.secondsThermallyLimited > 0 || phone.slowChargingReason != 0 {
                Label(phone.name == "iPad" ? "iPad is slowing charging (heat or battery protection)." : "iPhone is slowing charging (heat or battery protection).", systemImage: "thermometer.sun")
                    .font(.footnote).foregroundStyle(Palette.amber)
            }
            if let mac {
                Text("Measured by \(mac)").font(.caption).foregroundStyle(Palette.dim)
            }
        }
    }

    private func stat(_ label: LocalizedStringKey, _ watts: Double?) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(label).font(.caption).foregroundStyle(Palette.dim).lineLimit(1).fixedSize()
            Text(verbatim: Fmt.watts(watts)).font(.title3.weight(.semibold).monospacedDigit()).lineLimit(1).fixedSize()
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(10)
        .background(Palette.cardHigh, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
    }
}

extension PhoneBatteryCard {
    fileprivate func statRow(_ label: LocalizedStringKey, _ watts: Double?, highlight: Bool) -> some View {
        HStack {
            Text(label).foregroundStyle(Palette.dim)
            Spacer(minLength: 8)
            Text(verbatim: Fmt.watts(watts)).font(.title3.weight(.semibold).monospacedDigit())
                .foregroundStyle(highlight ? Palette.lime : .primary)
        }
        .padding(.horizontal, 12).padding(.vertical, 8)
        .background(Palette.cardHigh, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
    }
}

struct ToolsMissingCard: View {
    var body: some View {
        CardBox(title: Device.text("See your iPhone's real watts", "See your iPad's real watts")) {
            Text(Device.text("Plug the iPhone into this Mac and install libimobiledevice on the Mac (Terminal):", "Plug the iPad into this Mac and install libimobiledevice on the Mac (Terminal):"))
                .font(.subheadline).foregroundStyle(Palette.dim)
            Text(verbatim: "brew install libimobiledevice").font(.system(.subheadline, design: .monospaced)).textSelection(.enabled)
        }
    }
}
