import SwiftUI
import WattlyKit

/// Main window with sidebar navigation and detail area.
struct MainWindowView: View {
    @ObservedObject var viewModel: AppViewModel
    @State private var selection: SidebarItem = .dashboard

    enum SidebarItem: String, CaseIterable, Identifiable {
        case dashboard = "Dashboard"
        case chargeControl = "Charge Control"
        case fans = "Fans"
        case power = "Power & Thermal"
        case safety = "Safety"
        case alerts = "Alerts"
        case insights = "Insights"
        case benchmark = "Benchmark"
        case calibration = "Calibration"
        case schedule = "Schedule"
        case menuBar = "Menu Bar"
        case notifications = "Notifications"
        case connections = "Connections"
        case general = "General"
        case diagnostics = "Diagnostics"

        var id: String { rawValue }

        var icon: Image {
            switch self {
            case .dashboard: return Image(lucide: Lucide.layoutDashboard)
            case .chargeControl: return Image(lucide: Lucide.zap)
            case .fans: return Image(lucide: Lucide.gauge)
            case .power: return Image(lucide: Lucide.activity)
            case .safety: return Image(lucide: Lucide.shieldCheck)
            case .alerts: return Image(lucide: Lucide.heartPulse)
            case .insights: return Image(lucide: Lucide.trendingUp)
            case .benchmark: return Image(lucide: Lucide.chartBar)
            case .calibration: return Image(lucide: Lucide.rotateCcw)
            case .schedule: return Image(lucide: Lucide.calendarClock)
            case .menuBar: return Image(lucide: Lucide.panelTop)
            case .notifications: return Image(lucide: Lucide.bell)
            // No Lucide cable glyph is bundled; SF Symbols covers this one.
            case .connections: return Image(systemName: "cable.connector")
            case .general: return Image(lucide: Lucide.settings)
            case .diagnostics: return Image(lucide: Lucide.activity)
            }
        }

        var group: SidebarGroup {
            switch self {
            case .dashboard: return .top
            case .chargeControl, .fans, .power, .safety, .alerts, .insights, .benchmark, .calibration: return .batteryCare
            case .schedule: return .automations
            case .menuBar, .notifications: return .appearance
            case .connections, .general, .diagnostics: return .system
            }
        }
    }

    enum SidebarGroup: String, CaseIterable {
        case top = ""
        case batteryCare = "Battery Care"
        case automations = "Automations"
        case appearance = "Appearance"
        case system = "System"
    }

    var body: some View {
        NavigationSplitView {
            sidebar
        } detail: {
            detail
                .scrollContentBackground(.hidden)
                .background(PageBackground().ignoresSafeArea())
        }
        .tint(Brand.accent)
        .font(.system(size: 13 * viewModel.fontScale))
        .environment(\.fontScale, viewModel.fontScale)
        .frame(minWidth: 700, minHeight: 450)
        .sheet(isPresented: $viewModel.showSetupWizard) {
            SetupWizardView(viewModel: viewModel)
        }
    }

    // MARK: - Sidebar

    private var sidebar: some View {
        List(selection: $selection) {
            ForEach(SidebarGroup.allCases, id: \.self) { group in
                let items = SidebarItem.allCases.filter { $0.group == group }
                if group == .top {
                    ForEach(items) { item in
                        Label { Text(localized: item.rawValue) } icon: { item.icon.foregroundStyle(.secondary) }
                            .scaledFont(.body)
                            .tag(item)
                    }
                } else {
                    Section {
                        ForEach(items) { item in
                            Label { Text(localized: item.rawValue) } icon: { item.icon.foregroundStyle(.secondary) }
                                .scaledFont(.body)
                                .tag(item)
                        }
                    } header: {
                        Text(localized: group.rawValue)
                            .scaledFont(.subheadline, weight: .medium)
                    }
                }
            }

            Section {
                sidebarFooter
            }
        }
        .listStyle(.sidebar)
        .navigationSplitViewColumnWidth(min: 180, ideal: 220, max: 260)
    }

    private var sidebarFooter: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 6) {
                Text("\(viewModel.batteryStatus?.currentPercent ?? 0)%")
                    .scaledFont(.caption, weight: .medium, monospacedDigit: true)
                Text("|")
                    .scaledFont(.caption2)
                    .foregroundStyle(.quaternary)
                Text(viewModel.batteryStatus.map {
                    String(format: "%.0f%% health", $0.healthPercent)
                } ?? "-- health")
                    .scaledFont(.caption)
                    .foregroundStyle(.secondary)
            }

            if viewModel.chargeControlEnabled {
                HStack(spacing: 4) {
                    Text("Charge control active")
                        .scaledFont(.caption2)
                        .foregroundStyle(.secondary)
                }
            }
        }
        .padding(.vertical, 4)
    }

    // MARK: - Detail

    @ViewBuilder
    private var detail: some View {
        switch selection {
        case .dashboard:
            DashboardView(viewModel: viewModel)
        case .chargeControl:
            ChargeControlView(viewModel: viewModel)
        case .fans:
            FanControlView(viewModel: viewModel)
        case .power:
            PowerTelemetryView()
        case .safety:
            SafetyView(viewModel: viewModel)
        case .alerts:
            AlertsView()
        case .insights:
            InsightsTab()
                .navigationTitle("Insights")
        case .benchmark:
            BenchmarkView(viewModel: viewModel)
        case .calibration:
            CalibrationDetailView(viewModel: viewModel)
        case .schedule:
            ScheduleView(viewModel: viewModel)
        case .menuBar:
            MenuBarSettingsView(viewModel: viewModel)
        case .notifications:
            NotificationsSettingsView(viewModel: viewModel)
        case .connections:
            ConnectionsView(viewModel: viewModel)
        case .general:
            GeneralSettingsView(viewModel: viewModel)
        case .diagnostics:
            DiagnosticsView(viewModel: viewModel)
        }
    }
}
