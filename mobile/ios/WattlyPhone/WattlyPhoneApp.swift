import SwiftUI

@main
struct WattlyPhoneApp: App {
    @StateObject private var battery = PhoneBatteryModel()
    @StateObject private var link = MacLinkModel()
    @State private var tab = 0
    @Environment(\.scenePhase) private var phase

    var body: some Scene {
        WindowGroup {
            TabView(selection: $tab) {
                PhoneView(model: battery, link: link, tab: $tab)
                    .tabItem { Label(Device.text("iPhone", "iPad"), systemImage: "bolt.fill") }.tag(0)
                MacListView(link: link)
                    .tabItem { Label("Mac", systemImage: "cable.connector") }.tag(1)
                AboutView(model: battery)
                    .tabItem { Label("About", systemImage: "info.circle") }.tag(2)
            }
            .tint(Palette.lime)
            .preferredColorScheme(.dark)
            .onChange(of: phase, initial: true) { _, p in
                if p == .active { battery.start(); link.startBrowsing() } else { battery.stop(); link.stopBrowsing() }
            }
            // Keep polling the last Mac while the app is open, so the iPhone tab
            // can show measured numbers instead of the estimate.
            .task(id: "\(link.activePeer?.name ?? "")#\(link.generation)#\(phase == .active)") {
                guard phase == .active, let peer = link.activePeer else { return }
                await link.poll(peer)
            }
        }
    }
}
