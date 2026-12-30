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
            SectionLeadingIcon(icon: icon, size: 13)
            Text(localized: title)
                .scaledFont(.body)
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
        Text(localized: text)
            .scaledFont(.caption, weight: .medium)
            .foregroundStyle(color)
            .frame(maxWidth: .infinity)
            .padding(.vertical, 10)
            .background(Color.primary.opacity(0.05), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous)
                .strokeBorder(Color.primary.opacity(0.07), lineWidth: 1))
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
        .glassCard(.subtle)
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
        .accessibilityLabel("More info")
        .accessibilityHint(text)
        .popover(isPresented: $showPopover) {
            // Fixed width + vertical fixedSize so the popover grows to fit the
            // whole text instead of truncating it to one line.
            Text(localized: text)
                .scaledFont(.callout)
                .multilineTextAlignment(.leading)
                .fixedSize(horizontal: false, vertical: true)
                .frame(width: 260, alignment: .leading)
                .padding(12)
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
            SectionLeadingIcon(icon: icon, size: 15, color: .primary)
            Text(localized: title)
                .scaledFont(size: 14, weight: .semibold)
                .foregroundStyle(.primary)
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
    var size: CGFloat = 14
    var color: Color = .secondary

    var body: some View {
        // Plain glyph in a fixed-width slot so row titles line up; no tile behind it.
        icon
            .scaledFont(size: size, weight: .medium)
            .foregroundStyle(color)
            .frame(width: size + 8, alignment: .center)
    }
}
