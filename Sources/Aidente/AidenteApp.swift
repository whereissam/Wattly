import SwiftUI
import AidenteKit

/// App delegate for window lifecycle management.
final class AppDelegate: NSObject, NSApplicationDelegate {
    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        false  // Keep running in menu bar when window is closed
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        if !flag {
            // Reopen main window when Dock icon clicked
            for window in sender.windows {
                if window.identifier?.rawValue.contains("main") == true
                    || window.title == "Aidente" {
                    window.makeKeyAndOrderFront(nil)
                    return true
                }
            }
        }
        return true
    }
}

@main
struct AidenteApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) var appDelegate
    @StateObject private var viewModel = AppViewModel()
    @AppStorage("uiTextSize") private var uiTextSize: Int = 2

    private var dynamicTypeSize: DynamicTypeSize {
        switch uiTextSize {
        case 0: return .xSmall
        case 2: return .accessibility1
        case 3: return .accessibility3
        default: return .large
        }
    }

    var body: some Scene {
        Window("Aidente", id: "main") {
            MainWindowView(viewModel: viewModel)
                .frame(minWidth: 700, minHeight: 450)
                .dynamicTypeSize(dynamicTypeSize)
        }
        .defaultSize(width: 900, height: 600)

        MenuBarExtra {
            CompactPopover(viewModel: viewModel)
                .frame(width: 360)
                .dynamicTypeSize(dynamicTypeSize)
        } label: {
            MenuBarIcon(viewModel: viewModel)
        }
        .menuBarExtraStyle(.window)
    }
}
