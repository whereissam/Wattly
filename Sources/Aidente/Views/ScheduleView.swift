import SwiftUI
import AidenteKit

/// Schedule management: list schedules, add/edit, quick "ready by" actions.
struct ScheduleView: View {
    @ObservedObject var viewModel: AppViewModel
    @State private var showAddSheet = false
    @State private var editingEntry: ScheduleEntry?

    var body: some View {
        ScrollView {
            MasonryLayout(columns: 2, spacing: 16) {
                schedulesCard
                quickActionsCard
                if let active = viewModel.activeSchedule {
                    activeScheduleCard(active)
                }
            }
            .padding(20)
        }
        .navigationTitle("Schedule")
        .sheet(isPresented: $showAddSheet) {
            ScheduleEditSheet(viewModel: viewModel, entry: nil)
        }
        .sheet(item: $editingEntry) { entry in
            ScheduleEditSheet(viewModel: viewModel, entry: entry)
        }
    }

    // MARK: - Schedules

    private var schedulesCard: some View {
        MetricCard(title: "Charge Schedules", icon: Image(lucide: Lucide.calendarClock), iconColor: .blue) {
            VStack(alignment: .leading, spacing: 8) {
                if viewModel.scheduleEntries.isEmpty {
                    Text("No schedules configured. Add one to automate charging.")
                        .scaledFont(.caption)
                        .foregroundStyle(.secondary)
                } else {
                    ForEach(viewModel.scheduleEntries) { entry in
                        scheduleRow(entry)
                        if entry.id != viewModel.scheduleEntries.last?.id {
                            Divider()
                        }
                    }
                }

                Button {
                    showAddSheet = true
                } label: {
                    HStack(spacing: 6) {
                        Image(lucide: Lucide.circlePlus, pointSize: 12)
                        Text("Add Schedule")
                    }
                }
                .buttonStyle(.capsuleSmall)
            }
        }
    }

    // MARK: - Quick Actions

    private var quickActionsCard: some View {
        MetricCard(title: "Quick Add", icon: Image(systemName: "bolt.circle.fill"), iconColor: .green) {
            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Ready by 8:00 AM at 100%")
                            .scaledFont(.subheadline)
                        Text("Charge to 100% by 8 AM daily, starting as late as possible.")
                            .scaledFont(.caption)
                            .foregroundStyle(.secondary)
                    }
                    Spacer()
                    Button("Add") {
                        let entry = ScheduleEntry(
                            name: "Ready by 8:00",
                            mode: .readyBy,
                            days: Set(Weekday.allCases),
                            endTime: DateComponents(hour: 8, minute: 0),
                            targetPercent: 100,
                            outsidePercent: viewModel.chargeLimitPercent
                        )
                        viewModel.saveScheduleEntry(entry)
                    }
                    .buttonStyle(.capsuleSmall)
                }
            }
        }
    }

    // MARK: - Active Schedule

    private func activeScheduleCard(_ active: ScheduleEntry) -> some View {
        MetricCard(title: "Currently Active", icon: Image(systemName: "play.circle.fill"), iconColor: .blue) {
            HStack(spacing: 6) {
                Circle()
                    .fill(.blue)
                    .frame(width: 8, height: 8)
                VStack(alignment: .leading, spacing: 2) {
                    Text(active.name)
                        .scaledFont(.subheadline, weight: .medium)
                    Text(scheduleDescription(active))
                        .scaledFont(.caption)
                        .foregroundStyle(.secondary)
                }
            }
        }
    }

    // MARK: - Row

    private func scheduleRow(_ entry: ScheduleEntry) -> some View {
        HStack {
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 6) {
                    Text(entry.name)
                        .scaledFont(.subheadline, weight: .medium)
                    if entry.isOneTime {
                        Text("One-time")
                            .scaledFont(size: 8, weight: .medium)
                            .padding(.horizontal, 4)
                            .padding(.vertical, 1)
                            .background(.blue.opacity(0.2))
                            .foregroundStyle(.blue)
                            .clipShape(Capsule())
                    }
                }
                Text(scheduleDescription(entry))
                    .scaledFont(.caption)
                    .foregroundStyle(.secondary)
                HStack(spacing: 2) {
                    ForEach(Weekday.allCases) { day in
                        Text(day.initial)
                            .scaledFont(size: 8, weight: entry.days.contains(day) ? .bold : .regular)
                            .foregroundStyle(entry.days.contains(day) ? .primary : .quaternary)
                    }
                }
            }

            Spacer()

            Toggle("", isOn: Binding(
                get: { entry.enabled },
                set: { viewModel.toggleScheduleEntry(entry.id, enabled: $0) }
            ))
            .toggleStyle(.pill)
            .labelsHidden()

            Button {
                editingEntry = entry
            } label: {
                Image(lucide: Lucide.pencil, pointSize: 12)
            }
            .buttonStyle(.plain)

            Button {
                viewModel.removeScheduleEntry(entry.id)
            } label: {
                Image(lucide: Lucide.trash2, pointSize: 12)
                    .foregroundStyle(.red)
            }
            .buttonStyle(.plain)
        }
    }

    private func scheduleDescription(_ entry: ScheduleEntry) -> String {
        switch entry.mode {
        case .window:
            let start = ScheduleEntry.formatTime(entry.startTime)
            let end = ScheduleEntry.formatTime(entry.endTime)
            return "\(start)\u{2013}\(end): \(entry.targetPercent)%, otherwise \(entry.outsidePercent)%"
        case .readyBy:
            let time = ScheduleEntry.formatTime(entry.endTime)
            return "Ready by \(time) at \(entry.targetPercent)%, otherwise \(entry.outsidePercent)%"
        }
    }
}

// MARK: - Edit Sheet

private struct ScheduleEditSheet: View {
    @ObservedObject var viewModel: AppViewModel
    @Environment(\.dismiss) private var dismiss
    let entry: ScheduleEntry?

    @State private var name: String = ""
    @State private var mode: ScheduleMode = .window
    @State private var days: Set<Weekday> = Set(Weekday.allCases)
    @State private var startTime = Calendar.current.date(from: DateComponents(hour: 22, minute: 0)) ?? Date()
    @State private var endTime = Calendar.current.date(from: DateComponents(hour: 8, minute: 0)) ?? Date()
    @State private var targetPercent: Int = 100
    @State private var outsidePercent: Int = 80
    @State private var isOneTime: Bool = false

    var body: some View {
        VStack(spacing: 16) {
            Text(entry == nil ? "New Schedule" : "Edit Schedule")
                .scaledFont(.headline)

            Form {
                TextField("Name", text: $name)

                HStack {
                    Text("Mode")
                    Spacer()
                    StyledPicker(
                        selection: $mode,
                        options: [ScheduleMode.window, ScheduleMode.readyBy],
                        label: { $0 == .window ? "Time Window" : "Ready By" }
                    )
                }

                dayPicker

                if mode == .window {
                    DatePicker("Start", selection: $startTime, displayedComponents: .hourAndMinute)
                    DatePicker("End", selection: $endTime, displayedComponents: .hourAndMinute)
                } else {
                    DatePicker("Ready by", selection: $endTime, displayedComponents: .hourAndMinute)
                    Toggle("One-time (auto-delete after 24h)", isOn: $isOneTime)
                        .toggleStyle(.pill)
                }

                HStack {
                    Text("Target percent")
                    Spacer()
                    Text("\(targetPercent)%")
                        .monospacedDigit()
                    Stepper("", value: $targetPercent, in: 20...100, step: 5)
                        .labelsHidden()
                }

                HStack {
                    Text("Outside limit")
                    Spacer()
                    Text("\(outsidePercent)%")
                        .monospacedDigit()
                    Stepper("", value: $outsidePercent, in: 20...100, step: 5)
                        .labelsHidden()
                }
            }
            .formStyle(.grouped)

            HStack {
                Button("Cancel") { dismiss() }
                    .buttonStyle(.capsule)
                    .keyboardShortcut(.cancelAction)
                Spacer()
                Button(entry == nil ? "Add" : "Save") {
                    save()
                    dismiss()
                }
                .buttonStyle(.capsule)
                .keyboardShortcut(.defaultAction)
            }
        }
        .padding(24)
        .frame(width: 420, height: 500)
        .onAppear { loadEntry() }
    }

    private var dayPicker: some View {
        HStack(spacing: 4) {
            ForEach(Weekday.allCases) { day in
                Button {
                    if days.contains(day) { days.remove(day) }
                    else { days.insert(day) }
                } label: {
                    Text(day.initial)
                        .scaledFont(.caption, weight: .medium)
                        .frame(width: 28, height: 28)
                }
                .buttonStyle(.bordered)
                .tint(days.contains(day) ? .blue : .gray)
                .controlSize(.small)
            }
        }
    }

    private func loadEntry() {
        guard let entry else { return }
        name = entry.name
        mode = entry.mode
        days = entry.days
        startTime = dateFrom(entry.startTime)
        endTime = dateFrom(entry.endTime)
        targetPercent = entry.targetPercent
        outsidePercent = entry.outsidePercent
        isOneTime = entry.isOneTime
    }

    private func save() {
        let calendar = Calendar.current
        let startComps = calendar.dateComponents([.hour, .minute], from: startTime)
        let endComps = calendar.dateComponents([.hour, .minute], from: endTime)

        let defaultName: String
        if mode == .readyBy {
            defaultName = "Ready by \(ScheduleEntry.formatTime(endComps))"
        } else {
            defaultName = "\(ScheduleEntry.formatTime(startComps))\u{2013}\(ScheduleEntry.formatTime(endComps))"
        }

        let newEntry = ScheduleEntry(
            id: entry?.id ?? UUID(),
            name: name.isEmpty ? defaultName : name,
            enabled: entry?.enabled ?? true,
            mode: mode,
            days: days,
            startTime: startComps,
            endTime: endComps,
            targetPercent: targetPercent,
            outsidePercent: outsidePercent,
            isOneTime: isOneTime,
            createdAt: entry?.createdAt ?? Date()
        )

        viewModel.saveScheduleEntry(newEntry)
    }

    private func dateFrom(_ comps: DateComponents) -> Date {
        Calendar.current.date(from: DateComponents(hour: comps.hour ?? 0, minute: comps.minute ?? 0)) ?? Date()
    }
}
