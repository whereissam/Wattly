import SwiftUI
import AidenteKit

/// Main window with sidebar navigation and detail area.
struct MainWindowView: View {
    @ObservedObject var viewModel: AppViewModel
    @State private var selection: SidebarItem = .dashboard

    enum SidebarItem: String, CaseIterable, Identifiable {
        case dashboard = "Dashboard"
        case chargeControl = "Charge Control"
        case schedule = "Schedule"
        case safety = "Safety"
        case insights = "Insights"
        case calibration = "Calibration"
        case settings = "Settings"
        case diagnostics = "Diagnostics"

        var id: String { rawValue }

        var icon: String {
            switch self {
            case .dashboard: return "square.grid.2x2"
            case .chargeControl: return "bolt.fill"
            case .schedule: return "calendar.badge.clock"
            case .safety: return "shield.fill"
            case .insights: return "chart.line.uptrend.xyaxis"
            case .calibration: return "arrow.triangle.2.circlepath"
            case .settings: return "gear"
            case .diagnostics: return "stethoscope"
            }
        }

        var group: SidebarGroup {
            switch self {
            case .dashboard, .chargeControl, .schedule, .safety: return .battery
            case .insights, .calibration: return .analysis
            case .settings, .diagnostics: return .app
            }
        }
    }

    enum SidebarGroup: String, CaseIterable {
        case battery = "Battery"
        case analysis = "Analysis"
        case app = "App"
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
                Section(group.rawValue) {
                    ForEach(SidebarItem.allCases.filter { $0.group == group }) { item in
                        Label(item.rawValue, systemImage: item.icon)
                            .tag(item)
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
                    .font(.caption.weight(.medium))
                    .monospacedDigit()
                Text("|")
                    .font(.caption2)
                    .foregroundStyle(.quaternary)
                Text(viewModel.batteryStatus.map {
                    String(format: "%.0f%% health", $0.healthPercent)
                } ?? "-- health")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            if viewModel.chargeControlEnabled {
                HStack(spacing: 4) {
                    Circle()
                        .fill(.green)
                        .frame(width: 6, height: 6)
                    Text("Charge control active")
                        .font(.caption2)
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
        case .schedule:
            ScheduleView(viewModel: viewModel)
        case .safety:
            SafetyView(viewModel: viewModel)
        case .insights:
            InsightsTab()
                .navigationTitle("Insights")
        case .calibration:
            CalibrationDetailView(viewModel: viewModel)
        case .settings:
            SettingsView(viewModel: viewModel)
        case .diagnostics:
            DiagnosticsView(viewModel: viewModel)
        }
    }
}
