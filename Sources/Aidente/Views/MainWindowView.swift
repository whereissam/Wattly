import SwiftUI
import AidenteKit

/// Main window with sidebar navigation and detail area.
struct MainWindowView: View {
    @ObservedObject var viewModel: AppViewModel
    @State private var selection: SidebarItem = .dashboard

    enum SidebarItem: String, CaseIterable, Identifiable {
        case dashboard = "Dashboard"
        case chargeControl = "Charge Control"
        case safety = "Safety"
        case insights = "Insights"
        case calibration = "Calibration"
        case schedule = "Schedule"
        case menuBar = "Menu Bar"
        case notifications = "Notifications"
        case general = "General"
        case diagnostics = "Diagnostics"

        var id: String { rawValue }

        var icon: String {
            switch self {
            case .dashboard: return "square.grid.2x2"
            case .chargeControl: return "bolt.fill"
            case .safety: return "shield.fill"
            case .insights: return "chart.line.uptrend.xyaxis"
            case .calibration: return "arrow.triangle.2.circlepath"
            case .schedule: return "calendar.badge.clock"
            case .menuBar: return "menubar.rectangle"
            case .notifications: return "bell.fill"
            case .general: return "gear"
            case .diagnostics: return "stethoscope"
            }
        }

        var group: SidebarGroup {
            switch self {
            case .dashboard: return .top
            case .chargeControl, .safety, .insights, .calibration: return .batteryCare
            case .schedule: return .automations
            case .menuBar, .notifications: return .appearance
            case .general, .diagnostics: return .system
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
        }
        .frame(minWidth: 700, minHeight: 450)
    }

    // MARK: - Sidebar

    private var sidebar: some View {
        List(selection: $selection) {
            ForEach(SidebarGroup.allCases, id: \.self) { group in
                let items = SidebarItem.allCases.filter { $0.group == group }
                if group == .top {
                    ForEach(items) { item in
                        Label(item.rawValue, systemImage: item.icon)
                            .scaledFont(.body)
                            .tag(item)
                    }
                } else {
                    Section {
                        ForEach(items) { item in
                            Label(item.rawValue, systemImage: item.icon)
                                .scaledFont(.body)
                                .tag(item)
                        }
                    } header: {
                        Text(group.rawValue)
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
                    Circle()
                        .fill(.green)
                        .frame(width: 6, height: 6)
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
        case .safety:
            SafetyView(viewModel: viewModel)
        case .insights:
            InsightsTab()
                .navigationTitle("Insights")
        case .calibration:
            CalibrationDetailView(viewModel: viewModel)
        case .schedule:
            ScheduleView(viewModel: viewModel)
        case .menuBar:
            MenuBarSettingsView(viewModel: viewModel)
        case .notifications:
            NotificationsSettingsView(viewModel: viewModel)
        case .general:
            GeneralSettingsView(viewModel: viewModel)
        case .diagnostics:
            DiagnosticsView(viewModel: viewModel)
        }
    }
}
