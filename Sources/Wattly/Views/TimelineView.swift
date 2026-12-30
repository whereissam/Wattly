import SwiftUI
import WattlyKit

/// User-facing activity timeline showing recent charging events grouped by day.
struct ActivityTimelineView: View {
    let eventsByDay: [(date: Date, events: [TimelineEvent])]

    var body: some View {
        if eventsByDay.isEmpty {
            VStack(spacing: 8) {
                Image(systemName: "clock")
                    .font(.title2)
                    .foregroundStyle(.tertiary)
                Text("No activity yet")
                    .scaledFont(.caption)
                    .foregroundStyle(.tertiary)
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 16)
        } else {
            VStack(alignment: .leading, spacing: 12) {
                ForEach(Array(eventsByDay.prefix(3).enumerated()), id: \.offset) { _, dayGroup in
                    daySection(date: dayGroup.date, events: dayGroup.events)
                }
            }
        }
    }

    private func daySection(date: Date, events: [TimelineEvent]) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(dayLabel(date))
                .scaledFont(.caption2, weight: .semibold)
                .foregroundStyle(.tertiary)
                .textCase(.uppercase)

            ForEach(Array(events.prefix(8))) { event in
                eventRow(event)
            }

            if events.count > 8 {
                Text("+\(events.count - 8) more")
                    .scaledFont(size: 10)
                    .foregroundStyle(.tertiary)
                    .padding(.leading, 22)
            }
        }
    }

    private func eventRow(_ event: TimelineEvent) -> some View {
        HStack(spacing: 6) {
            Image(systemName: event.iconName)
                .scaledFont(size: 10)
                .foregroundStyle(eventColor(event))
                .frame(width: 14)

            Text(timeLabel(event.date))
                .scaledFont(size: 10, monospacedDigit: true)
                .foregroundStyle(.tertiary)
                .frame(width: 38, alignment: .leading)

            VStack(alignment: .leading, spacing: 1) {
                Text(localized: event.title)
                    .scaledFont(size: 11)
                    .lineLimit(1)

                if let subtitle = event.subtitle {
                    Text(localized: subtitle)
                        .scaledFont(size: 9)
                        .foregroundStyle(.tertiary)
                        .lineLimit(1)
                }
            }
        }
    }

    private func eventColor(_ event: TimelineEvent) -> Color {
        switch event.colorName {
        case "green": return .green
        case "red": return .red
        case "orange": return .orange
        case "yellow": return .yellow
        case "blue": return Brand.accent
        default: return .secondary
        }
    }

    private func dayLabel(_ date: Date) -> String {
        if Calendar.current.isDateInToday(date) {
            return "Today"
        } else if Calendar.current.isDateInYesterday(date) {
            return "Yesterday"
        } else {
            let formatter = DateFormatter()
            formatter.dateStyle = .medium
            formatter.timeStyle = .none
            return formatter.string(from: date)
        }
    }

    private func timeLabel(_ date: Date) -> String {
        let formatter = DateFormatter()
        formatter.dateFormat = "HH:mm"
        return formatter.string(from: date)
    }
}

/// Compact inline timeline for the popover — shows last 5 events.
struct CompactTimelineView: View {
    let events: [TimelineEvent]

    var body: some View {
        if events.isEmpty {
            EmptyView()
        } else {
            VStack(alignment: .leading, spacing: 4) {
                Text("Recent activity")
                    .scaledFont(.caption2, weight: .semibold)
                    .foregroundStyle(.tertiary)
                    .textCase(.uppercase)
                    .padding(.bottom, 2)

                ForEach(Array(events.prefix(5))) { event in
                    HStack(spacing: 5) {
                        Image(systemName: event.iconName)
                            .scaledFont(size: 9)
                            .foregroundStyle(color(for: event))
                            .frame(width: 12)

                        Text(relativeTime(event.date))
                            .scaledFont(size: 9, monospacedDigit: true)
                            .foregroundStyle(.tertiary)
                            .frame(width: 44, alignment: .leading)

                        Text(localized: event.title)
                            .scaledFont(size: 10)
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    }
                }
            }
            .padding(10)
            .background(
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .fill(.white.opacity(0.04))
            )
        }
    }

    private func color(for event: TimelineEvent) -> Color {
        switch event.colorName {
        case "green": return .green
        case "red": return .red
        case "orange": return .orange
        case "yellow": return .yellow
        case "blue": return Brand.accent
        default: return .secondary
        }
    }

    private func relativeTime(_ date: Date) -> String {
        let interval = Date().timeIntervalSince(date)
        if interval < 60 { return "now" }
        if interval < 3600 { return "\(Int(interval / 60))m ago" }
        if interval < 86400 { return "\(Int(interval / 3600))h ago" }
        return "\(Int(interval / 86400))d ago"
    }
}
