import SwiftUI
import os
import WattlyKit

private let logger = Logger(subsystem: BundleIDs.app, category: "AppScene")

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
        print("[Wattly] applicationDidFinishLaunching called")
        print("[Wattly] activationPolicy=\(NSApp.activationPolicy().rawValue)")  // 0=regular, 1=accessory, 2=prohibited

        // Set app icon from bundled .icns (works for both debug and release builds)
        if let iconURL = Bundle.main.url(forResource: "AppIcon", withExtension: "icns"),
           let icon = NSImage(contentsOf: iconURL) {
            NSApp.applicationIconImage = icon
        }

        setupStatusItem()
        startUpdateLoop()
        applyHotKeys()
        print("[Wattly] setupStatusItem done, statusItem=\(statusItem != nil), button=\(statusItem?.button != nil)")
        print("[Wattly] statusItem.isVisible=\(statusItem.isVisible)")
        print("[Wattly] button.window=\(statusItem.button?.window?.frame ?? .zero)")
        print("[Wattly] button.isHidden=\(statusItem.button?.isHidden ?? true)")

        // Show main window on first launch so the wizard sheet can appear
        if !viewModel.hasCompletedOnboarding {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { [weak self] in
                self?.showMainWindow()
            }
        }

        // Delayed check — is it still there after 2 seconds?
        DispatchQueue.main.asyncAfter(deadline: .now() + 2.0) { [weak self] in
            guard let self, let button = self.statusItem?.button else { return }
            print("[Wattly] 2s later: isVisible=\(self.statusItem.isVisible), button.window=\(button.window?.frame ?? .zero), button.frame=\(button.frame)")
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

    /// Bring the main window forward. SwiftUI names it "main-AppWindow-N",
    /// not "main", so match the prefix. Returns false when it was closed
    /// (SwiftUI then has to open a new one).
    @discardableResult
    func showMainWindow() -> Bool {
        popover.performClose(nil)
        NSApp.activate(ignoringOtherApps: true)
        guard let window = NSApp.windows.first(where: {
            ($0.identifier?.rawValue ?? "").hasPrefix("main") && $0.canBecomeMain
        }) else { return false }
        if window.isMiniaturized { window.deminiaturize(nil) }
        window.makeKeyAndOrderFront(nil)
        return true
    }

    // MARK: - Status Item

    private func setupStatusItem() {
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        statusItem.isVisible = true

        if let button = statusItem.button {
            button.target = self
            button.action = #selector(togglePopover(_:))
            button.image = Self.menuBarImage(systemName: "battery.100percent")
            button.imagePosition = .imageOnly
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

    // MARK: - Keyboard Shortcuts

    /// Register or remove the global shortcuts to match the setting.
    func applyHotKeys() {
        GlobalHotKeys.shared.setEnabled(viewModel.globalShortcutsEnabled) { [weak self] action in
            self?.performHotKey(action)
        }
    }

    private func performHotKey(_ action: GlobalHotKeys.Action) {
        switch action {
        case .togglePopover:
            NSApp.activate(ignoringOtherApps: true)
            togglePopover(nil)
        case .toggleChargeControl:
            viewModel.setExperimentalEnabled(!viewModel.experimentalEnabled)
            updateStatusItemButton()
        case .toggleTopUp:
            viewModel.handleWidgetCommand(.toggleTopUp)
            updateStatusItemButton()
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
        viewModel.refreshConnections()
        updateTask = Task {
            var tick = 0
            while !Task.isCancelled {
                updateStatusItemButton()
                tick += 1
                // USB-C port scanning does blocking IOKit + system_profiler work,
                // so it's throttled to roughly every 5th tick rather than every second.
                if tick % 5 == 0 {
                    viewModel.refreshConnections()
                }
                try? await Task.sleep(for: .seconds(1))
            }
        }
    }

    /// Create a template image for the menu bar from an SF Symbol name.
    private static func menuBarImage(systemName: String) -> NSImage {
        let config = NSImage.SymbolConfiguration(pointSize: 14, weight: .regular)
        let image = NSImage(systemSymbolName: systemName, accessibilityDescription: "Battery")?
            .withSymbolConfiguration(config)
            ?? NSImage(systemSymbolName: "battery.100percent", accessibilityDescription: "Battery")!
                .withSymbolConfiguration(config)!
        image.isTemplate = true
        return image
    }

    private func updateStatusItemButton() {
        guard let button = statusItem?.button else { return }

        let percent = viewModel.batteryStatus?.currentPercent ?? 0
        let isCharging = viewModel.batteryStatus?.isCharging ?? false
        let heatActive = viewModel.controlState?.isHeatProtectionActive ?? false
        let style = viewModel.resolvedIconStyle

        let name = MenuBarIconStyle.fallbackSymbol(heatActive: heatActive)

        let limit = viewModel.chargeControlEnabled ? viewModel.chargeLimitPercent : nil
        button.image = MenuBarGlyph.image(
            style: style, percent: percent, limit: limit,
            isCharging: isCharging, heatActive: heatActive
        ) ?? Self.menuBarImage(systemName: name)
    }
}

// MARK: - Status Bar Popover Wrapper

/// Wraps CompactPopover for use inside NSPopover, providing the fontScale environment.
private struct StatusBarPopoverView: View {
    @ObservedObject var viewModel: AppViewModel

    var body: some View {
        // Same width as the content: a wider frame left a strip of popover
        // material beside the content's own background.
        CompactPopover(viewModel: viewModel)
            .font(.system(size: 13 * viewModel.fontScale))
            .environment(\.fontScale, viewModel.fontScale)
    }
}

// MARK: - App Entry Point

@main
struct WattlyApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) var appDelegate

    var body: some Scene {
        Window("Wattly", id: "main") {
            MainWindowView(viewModel: appDelegate.viewModel)
                .frame(minWidth: 700, minHeight: 450)
        }
        .defaultSize(width: 900, height: 600)
    }
}
