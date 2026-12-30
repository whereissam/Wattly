import SwiftUI
import WattlyKit
import UserNotifications

// MARK: - Step Enum

enum SetupWizardStep: Int, CaseIterable {
    case welcome = 0
    case installHelper
    case notifications
    case recommendedSettings
    case allSet

    var title: String {
        switch self {
        case .welcome: return "Welcome to Wattly"
        case .installHelper: return "Install Helper"
        case .notifications: return "Notifications"
        case .recommendedSettings: return "Recommended Settings"
        case .allSet: return "You're All Set!"
        }
    }

    var nextLabel: String {
        switch self {
        case .welcome: return "Get Started"
        case .allSet: return "Open Wattly"
        default: return "Next"
        }
    }
}

/// Current onboarding version. Bump to re-trigger the wizard for existing users.
let currentOnboardingVersion = 1

// MARK: - Setup Wizard View

struct SetupWizardView: View {
    @ObservedObject var viewModel: AppViewModel
    @State private var currentStep: SetupWizardStep
    @State private var helperInstallAttempted: Bool = false
    @State private var notificationStatus: UNAuthorizationStatus?
    @State private var notificationRequested: Bool = false
    @State private var chosenMode: SettingsMode = .recommended

    enum SettingsMode {
        case recommended, manual
    }

    init(viewModel: AppViewModel) {
        self.viewModel = viewModel
        let raw = viewModel.onboardingStep
        _currentStep = State(initialValue: SetupWizardStep(rawValue: raw) ?? .welcome)
    }

    var body: some View {
        VStack(spacing: 0) {
            progressDots
                .padding(.top, 20)
                .padding(.bottom, 16)

            Divider()

            ScrollView {
                stepContent
                    .frame(maxWidth: .infinity)
                    .padding(.horizontal, 32)
                    .padding(.vertical, 20)
            }
            .frame(maxHeight: .infinity)

            Divider()

            navigationBar
                .padding(.horizontal, 24)
                .padding(.vertical, 16)
        }
        // A sheet can't be taller than the window it's attached to (default 600pt,
        // minus the title bar); a fixed 620pt pushed Back/Next below the window edge.
        // The step content scrolls, so a shorter, flexible height is safe.
        .frame(width: 560)
        .frame(minHeight: 360, idealHeight: 500, maxHeight: 620)
        .interactiveDismissDisabled(true)
        .animation(.easeInOut(duration: 0.2), value: currentStep)
    }

    // MARK: - Progress Dots

    private var progressDots: some View {
        HStack(spacing: 8) {
            ForEach(SetupWizardStep.allCases, id: \.rawValue) { step in
                Circle()
                    .fill(step == currentStep ? Brand.accent : Color.secondary.opacity(0.3))
                    .frame(width: 8, height: 8)
            }
        }
    }

    // MARK: - Step Content

    @ViewBuilder
    private var stepContent: some View {
        switch currentStep {
        case .welcome:
            welcomeContent
        case .installHelper:
            installHelperContent
        case .notifications:
            notificationsContent
        case .recommendedSettings:
            recommendedSettingsContent
        case .allSet:
            allSetContent
        }
    }

    // MARK: - Welcome

    private var welcomeContent: some View {
        VStack(spacing: 16) {
            Spacer()

            if let iconURL = Bundle.main.url(forResource: "AppIcon", withExtension: "icns"),
               let icon = NSImage(contentsOf: iconURL) {
                Image(nsImage: icon)
                    .resizable()
                    .frame(width: 80, height: 80)
            } else {
                Image(systemName: "battery.100percent.circle.fill")
                    .font(.system(size: 56))
                    .foregroundStyle(.green)
            }

            Text("Welcome to Wattly")
                .scaledFont(.title3, weight: .semibold)

            Text("Smart battery charge management for your Mac. Wattly helps extend your battery lifespan by controlling charge limits, monitoring temperature, and optimizing charging behavior.")
                .scaledFont(.subheadline)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .frame(maxWidth: 400)

            if let hw = viewModel.hardwareInfo {
                hardwareBadge(hw)
                    .padding(.top, 8)
            }

            Spacer()
        }
    }

    private func hardwareBadge(_ hw: HardwareInfo) -> some View {
        HStack(spacing: 8) {
            Image(systemName: "cpu")
                .foregroundStyle(supportColor(hw.support))
            VStack(alignment: .leading, spacing: 2) {
                Text("\(hw.chipName) — \(hw.modelIdentifier)")
                    .scaledFont(.caption, weight: .medium)
                Text(supportDescription(hw.support))
                    .scaledFont(.caption2)
                    .foregroundStyle(supportColor(hw.support))
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
        .background(supportColor(hw.support).opacity(0.1), in: RoundedRectangle(cornerRadius: 10))
    }

    private func supportColor(_ support: HardwareSupport) -> Color {
        switch support {
        case .full: return .green
        case .partial: return .orange
        case .readOnly: return .secondary
        case .unsupported: return .red
        }
    }

    private func supportDescription(_ support: HardwareSupport) -> String {
        switch support {
        case .full: return "Full charge control support"
        case .partial: return "Partial support — some features experimental"
        case .readOnly: return "Read-only — battery monitoring only"
        case .unsupported: return "Unsupported hardware"
        }
    }

    // MARK: - Install Helper

    private var installHelperContent: some View {
        VStack(spacing: 16) {
            Spacer()

            Image(lucide: Lucide.settings, pointSize: 40)
                .foregroundStyle(.orange)

            Text("Install Helper")
                .scaledFont(.title3, weight: .semibold)

            Text("Wattly needs a privileged background helper to communicate with battery hardware.")
                .scaledFont(.subheadline)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .frame(maxWidth: 400)

            VStack(alignment: .leading, spacing: 12) {
                Label {
                    Text("Reads and writes SMC keys to control charging behavior")
                        .scaledFont(.subheadline)
                } icon: {
                    Image(systemName: "bolt.batteryblock.fill")
                        .foregroundStyle(.secondary)
                        .frame(width: 22)
                }

                Label {
                    Text("macOS will show a \"Background Items Added\" notification — this is expected")
                        .scaledFont(.subheadline)
                } icon: {
                    Image(lucide: Lucide.bell)
                        .foregroundStyle(.secondary)
                        .frame(width: 22)
                }

                Label {
                    Text("You can remove it at any time from General → Uninstall Helper")
                        .scaledFont(.subheadline)
                } icon: {
                    Image(lucide: Lucide.trash2)
                        .foregroundStyle(.secondary)
                        .frame(width: 22)
                }
            }
            .frame(maxWidth: 380, alignment: .leading)
            .padding(.top, 4)

            if viewModel.helperInstalled {
                HStack(spacing: 6) {
                    Image(systemName: "checkmark.circle.fill")
                        .foregroundStyle(.green)
                    Text("Already installed")
                        .scaledFont(.subheadline, weight: .medium)
                        .foregroundStyle(.green)
                }
                .padding(.top, 4)
            } else if !isRunningFromAppBundle {
                HStack(spacing: 8) {
                    Image(systemName: "exclamationmark.triangle.fill")
                        .foregroundStyle(.orange)
                    Text("Not running from app bundle. Build and launch from .app to install.")
                        .scaledFont(.caption)
                        .foregroundStyle(.orange)
                }
                .padding(.top, 4)
            } else {
                Button("Install Helper") {
                    helperInstallAttempted = true
                    viewModel.confirmInstallHelper()
                }
                .buttonStyle(.capsuleProminent)
                .padding(.top, 4)

                if helperInstallAttempted, let error = viewModel.helperInstallError {
                    HStack(spacing: 4) {
                        Image(systemName: "xmark.circle.fill")
                            .foregroundStyle(.red)
                            .scaledFont(.caption)
                        Text(error)
                            .scaledFont(.caption2)
                            .foregroundStyle(.secondary)
                    }
                }
            }

            Spacer()
        }
    }

    // MARK: - Notifications

    private var notificationsContent: some View {
        VStack(spacing: 16) {
            Spacer()

            Image(lucide: Lucide.bell, pointSize: 40)
                .foregroundStyle(Brand.accent)

            Text("Notifications")
                .scaledFont(.title3, weight: .semibold)

            Text("Stay informed about important battery events.")
                .scaledFont(.subheadline)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .frame(maxWidth: 400)

            VStack(alignment: .leading, spacing: 10) {
                notificationBullet(icon: "battery.75percent", color: .green,
                                   text: "Charge limit reached")
                notificationBullet(icon: "thermometer.sun.fill", color: .orange,
                                   text: "Heat protection activated")
                notificationBullet(icon: "arrow.triangle.2.circlepath", color: Brand.accent,
                                   text: "Calibration phase changes")
                notificationBullet(icon: "exclamationmark.triangle.fill", color: .yellow,
                                   text: "Smart alerts for battery health")
            }
            .frame(maxWidth: 340, alignment: .leading)
            .padding(.top, 4)

            if let status = notificationStatus, status != .notDetermined {
                HStack(spacing: 6) {
                    if status == .authorized {
                        Image(systemName: "checkmark.circle.fill")
                            .foregroundStyle(.green)
                        Text("Notifications enabled")
                            .scaledFont(.subheadline, weight: .medium)
                            .foregroundStyle(.green)
                    } else if status == .denied {
                        Image(systemName: "xmark.circle.fill")
                            .foregroundStyle(.red)
                        Text("Denied — enable in System Settings → Notifications")
                            .scaledFont(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
                .padding(.top, 4)
            } else {
                Button("Enable Notifications") {
                    requestNotifications()
                }
                .buttonStyle(.capsuleProminent)
                .padding(.top, 4)
            }

            Spacer()
        }
        .onAppear { checkNotificationStatus() }
    }

    private func notificationBullet(icon: String, color: Color, text: String) -> some View {
        Label {
            Text(localized: text)
                .scaledFont(.subheadline)
        } icon: {
            Image(systemName: icon)
                .foregroundStyle(color)
                .frame(width: 20)
        }
    }

    private func requestNotifications() {
        notificationRequested = true
        NotificationManager.shared.requestAuthorization()
        // Check status after a short delay to allow the permission dialog to complete
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.0) {
            checkNotificationStatus()
        }
    }

    private func checkNotificationStatus() {
        guard Bundle.main.bundleIdentifier != nil else { return }
        UNUserNotificationCenter.current().getNotificationSettings { settings in
            let status = settings.authorizationStatus
            DispatchQueue.main.async {
                // Only show status if user has interacted or if previously authorized/denied
                if notificationRequested || status != .notDetermined {
                    notificationStatus = status
                }
            }
        }
    }

    // MARK: - Recommended Settings

    private var recommendedSettingsContent: some View {
        VStack(spacing: 16) {
            Spacer()

            Image(lucide: Lucide.sparkles, pointSize: 40)
                .foregroundStyle(.purple)

            Text("Choose Your Setup")
                .scaledFont(.title3, weight: .semibold)

            Text("Pick a starting configuration. You can always adjust settings later.")
                .scaledFont(.subheadline)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .frame(maxWidth: 400)

            HStack(spacing: 16) {
                settingsCard(
                    mode: .recommended,
                    icon: "checkmark.seal.fill",
                    iconColor: .green,
                    title: "Recommended",
                    items: [
                        "\(RecommendedModeDefaults.chargeLimit)% charge limit",
                        "Sailing mode enabled",
                        "Heat protection on",
                        "Notifications on"
                    ]
                )

                settingsCard(
                    mode: .manual,
                    icon: "slider.horizontal.3",
                    iconColor: .blue,
                    title: "Manual",
                    items: [
                        "Configure everything yourself",
                        "Start with defaults",
                        "Full control from day one",
                        ""
                    ]
                )
            }
            .fixedSize(horizontal: false, vertical: true)
            .padding(.top, 4)

            if viewModel.managedPolicy.isManaged {
                HStack(spacing: 6) {
                    Image(lucide: Lucide.lock)
                        .foregroundStyle(.orange)
                    Text("Some settings are managed by your organization")
                        .scaledFont(.caption)
                        .foregroundStyle(.orange)
                }
                .padding(.top, 4)
            }

            // macOS vs Wattly comparison
            comparisonSection

            Spacer()
        }
    }

    // MARK: - macOS vs Wattly Comparison

    private var comparisonSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("How is this different from macOS?")
                .scaledFont(.caption, weight: .semibold)
                .foregroundStyle(.secondary)

            HStack(alignment: .top, spacing: 16) {
                comparisonColumn(
                    title: "macOS Optimized Charging",
                    icon: "apple.logo",
                    color: .secondary,
                    items: [
                        "Learns from your usage patterns",
                        "Unpredictable timing",
                        "No control over target %",
                        "May charge to 100% unexpectedly"
                    ]
                )

                comparisonColumn(
                    title: "Wattly",
                    icon: "checkmark.shield.fill",
                    color: .green,
                    items: [
                        "Deterministic \u{2014} does exactly what you set",
                        "Immediate effect",
                        "You choose the limit",
                        "Full visibility into what's happening"
                    ]
                )
            }
        }
        .padding(12)
        .background(Color.primary.opacity(0.05))
        .clipShape(RoundedRectangle(cornerRadius: 10))
        .frame(maxWidth: 440)
        .padding(.top, 8)
    }

    private func comparisonColumn(title: String, icon: String, color: Color, items: [String]) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 4) {
                Image(systemName: icon)
                    .scaledFont(.caption)
                    .foregroundStyle(color)
                Text(localized: title)
                    .scaledFont(.caption, weight: .semibold)
                    .foregroundStyle(color)
            }

            ForEach(items, id: \.self) { item in
                HStack(alignment: .top, spacing: 4) {
                    Text("\u{2022}")
                        .scaledFont(.caption2)
                        .foregroundStyle(.tertiary)
                    Text(localized: item)
                        .scaledFont(.caption2)
                        .foregroundStyle(.secondary)
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func settingsCard(mode: SettingsMode, icon: String, iconColor: Color, title: String, items: [String]) -> some View {
        let isSelected = chosenMode == mode
        // A real Button (not onTapGesture) so the card is keyboard- and
        // VoiceOver-selectable and reports its selected state.
        return Button { chosenMode = mode } label: {
            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    Image(systemName: icon)
                        .foregroundStyle(iconColor)
                        .scaledFont(.title3)
                    Text(localized: title)
                        .scaledFont(.subheadline, weight: .semibold)
                        .foregroundStyle(.primary)
                    Spacer()
                    Image(systemName: isSelected ? "checkmark.circle.fill" : "circle")
                        .foregroundStyle(isSelected ? Brand.accent : Color.secondary.opacity(0.5))
                }

                ForEach(items.filter { !$0.isEmpty }, id: \.self) { item in
                    HStack(spacing: 6) {
                        Circle()
                            .fill(.secondary.opacity(0.5))
                            .frame(width: 4, height: 4)
                        Text(localized: item)
                            .scaledFont(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
            }
            .padding(16)
            // Fill the row's height so both cards line up.
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 12))
            .overlay(
                RoundedRectangle(cornerRadius: 12)
                    .stroke(isSelected ? Brand.accent : Color.secondary.opacity(0.15),
                            lineWidth: isSelected ? 2 : 1)
            )
            .contentShape(RoundedRectangle(cornerRadius: 12))
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(isSelected ? [.isSelected] : [])
    }

    // MARK: - All Set

    private var allSetContent: some View {
        VStack(spacing: 16) {
            Spacer()

            Image(systemName: "checkmark.circle.fill")
                .font(.system(size: 56))
                .foregroundStyle(.green)

            Text("You're All Set!")
                .scaledFont(.title3, weight: .semibold)

            Text("Wattly is ready to manage your battery.")
                .scaledFont(.subheadline)
                .foregroundStyle(.secondary)

            VStack(alignment: .leading, spacing: 10) {
                summaryRow(label: "Helper", value: viewModel.helperInstalled ? "Installed" : "Skipped",
                           color: viewModel.helperInstalled ? .green : .secondary)
                summaryRow(label: "Notifications",
                           value: notificationStatus == .authorized ? "Enabled" : "Skipped",
                           color: notificationStatus == .authorized ? .green : .secondary)
                summaryRow(label: "Settings",
                           value: chosenMode == .recommended ? "Recommended" : "Manual",
                           color: chosenMode == .recommended ? .green : Brand.accent)
            }
            .padding(16)
            .frame(maxWidth: 300)
            .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 12))

            Spacer()
        }
    }

    private func summaryRow(label: String, value: String, color: Color) -> some View {
        HStack {
            Text(localized: label)
                .scaledFont(.subheadline)
                .foregroundStyle(.secondary)
            Spacer()
            Text(value)
                .scaledFont(.subheadline, weight: .medium)
                .foregroundStyle(color)
        }
    }

    // MARK: - Navigation Bar

    private var navigationBar: some View {
        HStack {
            if currentStep != .welcome {
                Button("Back") {
                    goBack()
                }
                .buttonStyle(.capsule)
            }

            Spacer()

            Button(LocalizedStringKey(currentStep.nextLabel)) {
                if currentStep == .allSet {
                    completeWizard()
                } else {
                    advanceStep()
                }
            }
            .buttonStyle(.capsuleProminent)
            .keyboardShortcut(.defaultAction)
        }
    }

    // MARK: - Navigation Logic

    private func advanceStep() {
        guard let nextRaw = SetupWizardStep(rawValue: currentStep.rawValue + 1) else { return }
        currentStep = nextRaw
        viewModel.onboardingStep = nextRaw.rawValue
    }

    private func goBack() {
        guard let prevRaw = SetupWizardStep(rawValue: currentStep.rawValue - 1) else { return }
        currentStep = prevRaw
        viewModel.onboardingStep = prevRaw.rawValue
    }

    private func completeWizard() {
        if chosenMode == .recommended {
            viewModel.enableRecommendedMode()
        }
        viewModel.hasCompletedOnboarding = true
        viewModel.onboardingVersion = currentOnboardingVersion
        viewModel.onboardingStep = 0
        viewModel.showSetupWizard = false
        DripTips.shared.enable()
    }

    // MARK: - Helpers

    private var isRunningFromAppBundle: Bool {
        Bundle.main.bundleIdentifier != nil
    }
}
