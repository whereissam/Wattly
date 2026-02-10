import SwiftUI

/// Modern dropdown picker using Menu with a styled capsule button.
struct StyledPicker<SelectionValue: Hashable>: View {
    let selection: Binding<SelectionValue>
    let options: [SelectionValue]
    let label: (SelectionValue) -> String

    var body: some View {
        Menu {
            ForEach(options, id: \.self) { option in
                Button {
                    selection.wrappedValue = option
                } label: {
                    HStack {
                        Text(label(option))
                        if selection.wrappedValue == option {
                            Image(systemName: "checkmark")
                        }
                    }
                }
            }
        } label: {
            HStack(spacing: 6) {
                Text(label(selection.wrappedValue))
                    .scaledFont(.subheadline, weight: .medium)
                Image(systemName: "chevron.up.chevron.down")
                    .scaledFont(size: 9, weight: .medium)
                    .foregroundStyle(.tertiary)
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 6)
            .background(.quaternary, in: Capsule())
        }
        .buttonStyle(.plain)
    }
}
