import SwiftUI
import os
import AidenteKit

private let logger = Logger(subsystem: "com.aidente.app", category: "AppScene")

/// App delegate: owns the view model, creates the NSStatusItem menu bar icon,
/// and hosts the compact popover via NSPopover.
///
/// SwiftUI's `MenuBarExtra` does not work reliably in SPM-only builds, so we
/// use the proven `NSStatusBar` + `NSPopover` approach instead.
@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    let viewModel = AppViewModel()

    private var statusItem: NSStatusItem!
    private var popover: NSPopover!
    private var updateTask: Task<Void, Never>?

    // MARK: - Lifecycle

    func applicationDidFinishLaunching(_ notification: Notification) {
        print("[Aidente] applicationDidFinishLaunching called")
        print("[Aidente] activationPolicy=\(NSApp.activationPolicy().rawValue)")  // 0=regular, 1=accessory, 2=prohibited
        setupStatusItem()
        startUpdateLoop()
        print("[Aidente] setupStatusItem done, statusItem=\(statusItem != nil), button=\(statusItem?.button != nil)")
        print("[Aidente] statusItem.isVisible=\(statusItem.isVisible)")
        print("[Aidente] button.window=\(statusItem.button?.window?.frame ?? .zero)")
        print("[Aidente] button.isHidden=\(statusItem.button?.isHidden ?? true)")

        // Delayed check — is it still there after 2 seconds?
        DispatchQueue.main.asyncAfter(deadline: .now() + 2.0) { [weak self] in
            guard let self, let button = self.statusItem?.button else { return }
            print("[Aidente] 2s later: isVisible=\(self.statusItem.isVisible), button.window=\(button.window?.frame ?? .zero), button.frame=\(button.frame)")
        }
    }

    func applicationWillTerminate(_ notification: Notification) {
        updateTask?.cancel()
        updateTask = nil
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        false  // Keep running in menu bar when window is closed
    }

    /// Reopen the main window when the user launches via Spotlight / Finder
    /// while the app is already running (LSUIElement agent apps receive this).
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        if !flag { showMainWindow() }
        return true
    }

    func showMainWindow() {
        NSApp.activate(ignoringOtherApps: true)
        if let window = NSApp.windows.first(where: { $0.identifier?.rawValue == "main" }) {
            window.makeKeyAndOrderFront(nil)
        }
    }

    // MARK: - Status Item

    private func setupStatusItem() {
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        statusItem.isVisible = true

        if let button = statusItem.button {
            button.target = self
            button.action = #selector(togglePopover(_:))
            button.title = "Ai"
            button.image = NSImage(systemSymbolName: "battery.100percent", accessibilityDescription: "Battery")
            button.imagePosition = .imageLeading
            print("[Aidente] button.frame=\(button.frame), image=\(button.image != nil), title=\(button.title)")
        } else {
            print("[Aidente] WARNING: statusItem.button is nil!")
        }

        popover = NSPopover()
        popover.behavior = .transient
        popover.animates = true
        popover.contentViewController = NSHostingController(
            rootView: StatusBarPopoverView(viewModel: viewModel)
        )

        // Delay the first update to ensure the button is established in the menu bar
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.0) { [weak self] in
            self?.updateStatusItemButton()
        }
    }

    @objc private func togglePopover(_ sender: Any?) {
        if popover.isShown {
            popover.performClose(sender)
        } else if let button = statusItem.button {
            popover.show(relativeTo: button.bounds, of: button, preferredEdge: .minY)
            popover.contentViewController?.view.window?.makeKey()
        }
    }

    // MARK: - Icon Updates

    private func startUpdateLoop() {
        updateTask = Task {
            while !Task.isCancelled {
                updateStatusItemButton()
                try? await Task.sleep(for: .seconds(1))
            }
        }
    }

    private func updateStatusItemButton() {
        guard let button = statusItem?.button else { return }

        let percent = viewModel.batteryStatus?.currentPercent ?? 0
        let isCharging = viewModel.batteryStatus?.isCharging ?? false
        let limitActive = viewModel.controlState?.isActive ?? false
        let heatActive = viewModel.controlState?.isHeatProtectionActive ?? false
        let style = viewModel.resolvedIconStyle

        let name = style.iconName(
            percent: percent,
            isCharging: isCharging,
            limitActive: limitActive,
            heatActive: heatActive
        )

        let image = NSImage(systemSymbolName: name, accessibilityDescription: "Battery")
            ?? NSImage(systemSymbolName: "battery.100percent", accessibilityDescription: "Battery")
        if let image {
            let config = NSImage.SymbolConfiguration(pointSize: 14, weight: .regular)
            button.image = image.withSymbolConfiguration(config) ?? image
        }

        var textParts: [String] = []
        if viewModel.showPercentInMenuBar {
            if viewModel.showHardwarePercent,
               let raw = viewModel.batteryStatus?.rawPercent, raw != percent {
                textParts.append("\(percent)%(\(raw)%)")
            } else {
                textParts.append("\(percent)%")
            }
        }
        if viewModel.showWattsInMenuBar, let watts = viewModel.currentWatts {
            textParts.append(String(format: "%.0fW", watts))
        }

        if textParts.isEmpty {
            button.title = ""
            button.imagePosition = .imageOnly
        } else {
            let text = " " + textParts.joined(separator: " ")
            let font = NSFont.monospacedDigitSystemFont(ofSize: 11, weight: .medium)
            button.attributedTitle = NSAttributedString(string: text, attributes: [.font: font])
            button.imagePosition = .imageLeading
        }
    }
}

// MARK: - Status Bar Popover Wrapper

/// Wraps CompactPopover for use inside NSPopover, providing the fontScale environment.
private struct StatusBarPopoverView: View {
    @ObservedObject var viewModel: AppViewModel

    var body: some View {
        CompactPopover(viewModel: viewModel)
            .frame(width: 360)
            .environment(\.fontScale, viewModel.fontScale)
    }
}

// MARK: - App Entry Point

@main
struct AidenteApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) var appDelegate

    var body: some Scene {
        Window("Aidente", id: "main") {
            MainWindowView(viewModel: appDelegate.viewModel)
                .frame(minWidth: 700, minHeight: 450)
                .environment(\.fontScale, appDelegate.viewModel.fontScale)
        }
        .defaultSize(width: 900, height: 600)
    }
}
