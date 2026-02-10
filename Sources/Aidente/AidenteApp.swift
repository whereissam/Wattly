import SwiftUI
import os
import AidenteKit

private let logger = Logger(subsystem: "com.aidente.app", category: "AppScene")

/// App delegate for window lifecycle management.
final class AppDelegate: NSObject, NSApplicationDelegate {
    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        false  // Keep running in menu bar when window is closed
    }
}

@main
struct AidenteApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) var appDelegate
    @StateObject private var viewModel = AppViewModel()

    var body: some Scene {
        Window("Aidente", id: "main") {
            MainWindowView(viewModel: viewModel)
                .frame(minWidth: 700, minHeight: 450)
                .environment(\.fontScale, viewModel.fontScale)
        }
        .defaultSize(width: 900, height: 600)

        MenuBarExtra {
            CompactPopover(viewModel: viewModel)
                .frame(width: 360)
                .environment(\.fontScale, viewModel.fontScale)
        } label: {
            MenuBarIcon(viewModel: viewModel)
        }
        .menuBarExtraStyle(.window)

        #if DEBUG
        MenuBarExtra("Debug", systemImage: "ant.fill") {
            VStack(alignment: .leading, spacing: 8) {
                Text("Debug: Menu bar is working")
                    .font(.headline)
                Text("Battery: \(viewModel.batteryStatus != nil ? "loaded" : "nil")")
                Text("Control: \(viewModel.controlState != nil ? "loaded" : "nil")")
                Text("Percent: \(viewModel.batteryStatus?.currentPercent ?? -1)")
            }
            .padding(12)
        }
        #endif
    }
}
