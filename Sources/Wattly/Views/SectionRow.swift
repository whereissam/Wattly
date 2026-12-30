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
        HStack(spacing: 10) {
            SectionLeadingIcon(icon: icon, size: 15)
            Text(localized: title)
                .scaledFont(.body, weight: .medium)
                .lineLimit(2)
            if let tooltip {
                TooltipButton(tooltip)
            }
            Spacer(minLength: 12)
            trailing()
        }
        .padding(.vertical, 3)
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
            .scaledFont(.callout, weight: .medium)
            .foregroundStyle(color == .secondary || color == .primary
                             ? AnyShapeStyle(.primary.opacity(0.75)) : AnyShapeStyle(color))
            .multilineTextAlignment(.center)
            .fixedSize(horizontal: false, vertical: true)
            .settingsPanel()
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
        .settingsPanel(alignment: .leading)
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
        HStack(spacing: 10) {
            SectionLeadingIcon(icon: icon, size: 15)
            Text(localized: title)
                .scaledFont(.body, weight: .semibold)
        }
        .padding(.top, 6)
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

// MARK: - Settings panel

extension View {
    /// The grey rounded panel every settings page uses under a row: one
    /// surface, no glass, no tint.
    func settingsPanel(alignment: Alignment = .center) -> some View {
        self
            .padding(.horizontal, 16)
            .padding(.vertical, 14)
            .frame(maxWidth: .infinity, minHeight: 50, alignment: alignment)
            .background(Color.primary.opacity(0.06), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous)
                .strokeBorder(Color.primary.opacity(0.06), lineWidth: 1))
    }
}

/// Page shell for settings pages: graphite background, full width, even
/// spacing between sections instead of divider lines.
struct SettingsPage<Content: View>: View {
    @ViewBuilder let content: () -> Content

    var body: some View {
        ZStack {
            PageBackground().ignoresSafeArea()
            ScrollView(.vertical, showsIndicators: false) {
                VStack(alignment: .leading, spacing: 22) {
                    content()
                }
                .padding(.horizontal, 22)
                .padding(.vertical, 18)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
    }
}
