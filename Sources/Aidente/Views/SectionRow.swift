import SwiftUI

// MARK: - Section Row

/// AlDente-style row: modern icon + title + optional tooltip + trailing control.
struct SectionRow<Trailing: View>: View {
    let icon: Image
    let title: String
    let tooltip: String?
    @ViewBuilder let trailing: () -> Trailing

    init(
        _ icon: Image,
        _ title: String,
        tooltip: String? = nil,
        @ViewBuilder trailing: @escaping () -> Trailing = { EmptyView() }
    ) {
        self.icon = icon
        self.title = title
        self.tooltip = tooltip
        self.trailing = trailing
    }

    var body: some View {
        HStack(spacing: 8) {
            SectionLeadingIcon(icon: icon)
            Text(title)
                .scaledFont(.subheadline, weight: .medium)
            if let tooltip {
                TooltipButton(tooltip)
            }
            Spacer()
            trailing()
        }
        .padding(.vertical, 2)
    }
}

// MARK: - Section Row with Toggle

/// Convenience for a row with a toggle on the right.
struct SectionToggleRow: View {
    let icon: Image
    let title: String
    let tooltip: String?
    @Binding var isOn: Bool
    var disabled: Bool = false

    init(
        _ icon: Image,
        _ title: String,
        tooltip: String? = nil,
        isOn: Binding<Bool>,
        disabled: Bool = false
    ) {
        self.icon = icon
        self.title = title
        self.tooltip = tooltip
        self._isOn = isOn
        self.disabled = disabled
    }

    var body: some View {
        SectionRow(icon, title, tooltip: tooltip) {
            Toggle("", isOn: $isOn)
                .toggleStyle(.pill)
                .labelsHidden()
                .disabled(disabled)
        }
    }
}

// MARK: - Status Pill

/// Dark rounded status bar like AlDente: "Sailing Mode deactivated."
struct StatusPill: View {
    let text: String
    var color: Color = .primary

    var body: some View {
        Text(text)
            .scaledFont(.caption, weight: .medium)
            .foregroundStyle(color)
            .frame(maxWidth: .infinity)
            .padding(.vertical, 10)
            .background(.quaternary.opacity(0.5), in: RoundedRectangle(cornerRadius: 10))
    }
}

// MARK: - Grouped Card

/// Dark background card for grouped sub-items (like AlDente's MagSafe LED settings).
struct GroupedCard<Content: View>: View {
    @ViewBuilder let content: () -> Content

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            content()
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(.ultraThinMaterial.opacity(0.5), in: RoundedRectangle(cornerRadius: 12))
    }
}

// MARK: - Tooltip Button

/// Small (?) circle button that shows a popover on hover/click.
struct TooltipButton: View {
    let text: String
    @State private var showPopover = false

    init(_ text: String) {
        self.text = text
    }

    var body: some View {
        Button {
            showPopover.toggle()
        } label: {
            Image(systemName: "questionmark.circle")
                .scaledFont(.caption)
                .foregroundStyle(.tertiary)
        }
        .buttonStyle(.plain)
        .popover(isPresented: $showPopover) {
            Text(text)
                .scaledFont(.caption)
                .padding(12)
                .frame(maxWidth: 250)
        }
    }
}

// MARK: - Section Header

/// Section header with modern iconography.
struct SectionHeader: View {
    let icon: Image
    let title: String

    init(_ icon: Image, _ title: String) {
        self.icon = icon
        self.title = title
    }

    var body: some View {
        HStack(spacing: 6) {
            SectionLeadingIcon(icon: icon, size: 14)
            Text(title)
                .scaledFont(.subheadline, weight: .semibold)
                .foregroundStyle(.secondary)
        }
        .padding(.top, 8)
    }
}

// MARK: - Lock Badge

/// Small lock icon for pro/disabled features.
struct LockBadge: View {
    var body: some View {
        Image(systemName: "lock.fill")
            .scaledFont(.caption2)
            .foregroundStyle(.tertiary)
    }
}

private struct SectionLeadingIcon: View {
    let icon: Image
    var size: CGFloat = 16

    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .fill(.white.opacity(0.06))
            icon
                .scaledFont(size: size, weight: .semibold)
                .foregroundStyle(.secondary)
        }
        .frame(width: 28, height: 28)
    }
}
