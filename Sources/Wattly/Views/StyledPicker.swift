import SwiftUI

/// Inline pill-style segmented picker with animated selection highlight.
struct PillSegmentedPicker<SelectionValue: Hashable>: View {
    @Binding var selection: SelectionValue
    let options: [SelectionValue]
    let label: (SelectionValue) -> String

    var body: some View {
        HStack(spacing: 2) {
            ForEach(options, id: \.self) { option in
                Button {
                    withAnimation(.easeInOut(duration: 0.2)) {
                        selection = option
                    }
                } label: {
                    Text(localized: label(option))
                        .scaledFont(.caption, weight: selection == option ? .semibold : .regular)
                        .foregroundStyle(selection == option ? Brand.greenBright : .secondary)
                        .padding(.horizontal, 12)
                        .padding(.vertical, 6)
                        .background(
                            Capsule().fill(selection == option ? Brand.accent.opacity(0.16) : .clear)
                        )
                        .overlay(
                            Capsule().strokeBorder(selection == option ? Brand.accent.opacity(0.55) : .clear, lineWidth: 1)
                        )
                        .contentShape(Capsule())
                }
                .buttonStyle(.plain)
            }
        }
        .padding(3)
        .background(Capsule().fill(Color.primary.opacity(0.06)))
        .overlay(Capsule().strokeBorder(Color.primary.opacity(0.08), lineWidth: 1))
    }
}

/// Dropdown picker. Uses the native macOS pop-up button so the menu, checkmark,
/// keyboard handling and VoiceOver all behave like the rest of the system
/// (the previous hand-drawn Menu mismatched font sizes and checkmark alignment).
struct StyledPicker<SelectionValue: Hashable>: View {
    @Binding var selection: SelectionValue
    let options: [SelectionValue]
    let label: (SelectionValue) -> String

    var body: some View {
        Picker(label(selection), selection: $selection) {
            ForEach(options, id: \.self) { option in
                Text(localized: label(option)).tag(option)
            }
        }
        .pickerStyle(.menu)
        .labelsHidden()
        .fixedSize()
    }
}

/// Numeric setting: the value plus a native stepper. Use for numbers in a range
/// (a long dropdown of 2%, 3%, 4% … is hard to scan).
struct ValueStepper<Value: Strideable & Comparable>: View where Value.Stride: SignedNumeric {
    @Binding var value: Value
    let range: ClosedRange<Value>
    var step: Value.Stride = 1
    let label: (Value) -> String

    var body: some View {
        HStack(spacing: 6) {
            Text(localized: label(value))
                .scaledFont(.body, weight: .medium, monospacedDigit: true)
                .frame(minWidth: 40, alignment: .trailing)
            Stepper("", value: $value, in: range, step: step)
                .labelsHidden()
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(label(value))
        .accessibilityAdjustableAction { direction in
            switch direction {
            case .increment: value = min(range.upperBound, value.advanced(by: step))
            case .decrement: value = max(range.lowerBound, value.advanced(by: -step))
            @unknown default: break
            }
        }
    }
}
