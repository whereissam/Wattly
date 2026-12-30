import SwiftUI
import WattlyLinkKit

struct PhoneView: View {
    @ObservedObject var model: PhoneBatteryModel
    @ObservedObject var link: MacLinkModel
    @Binding var tab: Int

    private var measured: (phone: LinkPhone, mac: String)? { link.measuredPhone(now: model.now) }

    var body: some View {
        ScrollView {
            VStack(spacing: 12) {
                if let m = measured {
                    measuredHero(m.phone, mac: m.mac)
                    PhoneBatteryCard(phone: m.phone, mac: m.mac)
                } else {
                    hero
                }
                statusCard
                if let start = model.sessionStart, let level = model.level, level > start.level || model.isCharging {
                    sessionCard(start: start, level: level)
                }
                if measured == nil { limitsCard }
                tipsCard
            }
            .padding(16)
            .readableWidth()
        }
        .background(Palette.bg)
    }

    private var hero: some View {
        VStack(spacing: 6) {
            HStack(alignment: .lastTextBaseline, spacing: 4) {
                if model.estimatedWatts != nil {
                    Text(verbatim: "≈").font(.system(size: 40, weight: .semibold)).foregroundStyle(Palette.dim)
                }
                Text(verbatim: model.estimatedWatts.map { String(format: $0 >= 10 ? "%.0f" : "%.1f", $0) } ?? "--")
                    .font(.system(size: 84, weight: .bold, design: .rounded))
                    .foregroundStyle(model.estimatedWatts == nil ? Palette.dim : model.isCharging ? Palette.lime : .primary)
                Text(verbatim: "W").font(.system(size: 32)).foregroundStyle(Palette.dim)
            }
            Text(heroCaption).font(.subheadline).foregroundStyle(Palette.dim).multilineTextAlignment(.center)
            HStack(spacing: 8) {
                if let level = model.level { Pill(text: Text(verbatim: "\(level)%")) }
                Pill(text: Text(stateLabel))
                if model.lowPower { Pill(text: Text("Low Power")) }
            }
            .padding(.top, 8)
        }
        .padding(.top, 24)
        .padding(.bottom, 8)
    }

    private func measuredHero(_ p: LinkPhone, mac: String) -> some View {
        let w = p.chargerWatts ?? p.batteryWatts
        return VStack(spacing: 6) {
            HStack(alignment: .lastTextBaseline, spacing: 4) {
                Text(verbatim: Fmt.watts(w).replacingOccurrences(of: " W", with: ""))
                    .font(.system(size: 84, weight: .bold, design: .rounded))
                    .foregroundStyle(p.isCharging ? Palette.lime : .primary)
                Text(verbatim: "W").font(.system(size: 32)).foregroundStyle(Palette.dim)
            }
            Text(p.chargerWatts != nil ? "Measured from the charger" : "Measured into the battery")
                .font(.subheadline).foregroundStyle(Palette.dim)
        }
        .padding(.top, 24).padding(.bottom, 8)
    }

    private var heroCaption: LocalizedStringKey {
        if !model.isCharging { return model.isPlugged ? "Plugged in, not charging" : "Plug in to estimate charging watts" }
        guard let rate = model.rate else {
            return model.estimator.stepSize == 5
                ? "Measuring… iOS reports this battery in 5% steps, so the first number takes a while. Keep Wattly open."
                : "Measuring… the first number shows after the battery gains a step. Keep Wattly open."
        }
        let since = rate.since.formatted(date: .omitted, time: .shortened)
        return rate.quality == .precise
            ? "Estimated power into the battery"
            : "Rough average since \(since). Keep Wattly open for a closer number."
    }

    private var stateLabel: LocalizedStringKey {
        switch model.state {
        case .charging: "Charging"
        case .full: "Full"
        case .unplugged: "On battery"
        default: "Unknown"
        }
    }

    private var statusCard: some View {
        CardBox(title: Device.text("This iPhone", "This iPad")) {
            KV(label: "Model", value: DeviceBattery.modelIdentifier)
            KV(label: "Battery size", value: "\(model.capacityMah) mAh" + (model.capacityIsGuess ? " ?" : ""))
            KV(label: "Speed", value: model.rate.map { String(format: "%.2f %%/min", $0.percentPerMinute) } ?? "—")
            if let step = model.estimator.stepSize { KV(label: "Level steps", value: "\(step)%") }
            KV(label: "Thermal state", value: thermalLabel)
        }
    }

    private func sessionCard(start: ChargeRateEstimator.Step, level: Int) -> some View {
        CardBox(title: "This charge") {
            KV(label: "Started", value: start.time.formatted(date: .omitted, time: .shortened) + " · \(start.level)%")
            KV(label: "Added", value: "+\(max(0, level - start.level))%")
            if level < 80 { KV(label: "To 80%", value: Fmt.minutes(model.estimator.minutes(from: level, to: 80))) }
            if level < 100 { KV(label: "To 100% (at this speed)", value: Fmt.minutes(model.estimator.minutes(from: level, to: 100))) }
        }
    }

    private var limitsCard: some View {
        CardBox(title: "Why an estimate?") {
            Text("iOS does not let apps read charging watts, voltage, current or the cable. Wattly times how fast the level rises and multiplies by your battery size. iOS pauses apps in the background, so keep Wattly open while charging for the best number.")
                .font(.subheadline).foregroundStyle(Palette.dim)
            Text(Device.text("For exact numbers and cable details, plug the iPhone into a Mac running Wattly and open the Mac tab.", "For exact numbers and cable details, plug the iPad into a Mac running Wattly and open the Mac tab."))
                .font(.subheadline).foregroundStyle(Palette.dim)
            Button { tab = 1 } label: { Label("Open Mac tab", systemImage: "laptopcomputer") }
                .buttonStyle(.borderedProminent).tint(Palette.lime).foregroundStyle(.black)
        }
    }

    private var tipsCard: some View {
        CardBox(title: "Charge faster") {
            Text(Device.isPad ? "• Use a USB-C Power Delivery charger of 30 W or more; iPad charges much faster than with a phone charger.\n• Use a USB-C to USB-C cable; a slow USB-A cable or adapter is the usual bottleneck.\n• Charging slows down above 80% on purpose, and when the iPad is hot." : "• Use a USB-C Power Delivery charger of 20 W or more.\n• Any USB-C to USB-C cable carries 60 W, enough for every iPhone; a slow USB-A cable or adapter is the usual bottleneck.\n• Above 80% iPhone slows down on purpose, and it slows down when hot.\n• Optimized Charging may pause at 80% overnight.")
                .font(.subheadline).foregroundStyle(Palette.dim)
        }
    }

    private var thermalLabel: String {
        switch model.thermal {
        case .nominal: String(localized: "Normal")
        case .fair: String(localized: "Warm")
        case .serious: String(localized: "Hot – charging slowed")
        case .critical: String(localized: "Too hot")
        @unknown default: "—"
        }
    }
}
