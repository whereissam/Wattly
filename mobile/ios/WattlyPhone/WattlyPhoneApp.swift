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
                PhoneView(model: battery, tab: $tab)
                    .tabItem { Label("iPhone", systemImage: "bolt.fill") }.tag(0)
                MacListView(link: link)
                    .tabItem { Label("Mac", systemImage: "cable.connector") }.tag(1)
                AboutView(model: battery)
                    .tabItem { Label("About", systemImage: "info.circle") }.tag(2)
            }
            .tint(Palette.lime)
            .preferredColorScheme(.dark)
            .onChange(of: phase, initial: true) { _, p in
                if p == .active { battery.start() } else { battery.stop() }
            }
        }
    }
}
