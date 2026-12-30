import SwiftUI

/// Modern slider with colored fill track, round thumb, and editable text field.
struct StyledSlider: View {
    @Binding var value: Double
    let range: ClosedRange<Double>
    var step: Double = 1
    var tint: Color = Brand.accent
    var disabled: Bool = false
    var suffix: String = ""
    var intOnly: Bool = true
    /// Hide the editable value box when the caller shows the value itself.
    var showsValue: Bool = true

    @State private var isDragging = false
    @State private var isEditing = false
    @State private var editText = ""
    @FocusState private var textFieldFocused: Bool

    var body: some View {
        HStack(spacing: 10) {
            slider
            if showsValue { valueField }
        }
        .opacity(disabled ? 0.4 : 1.0)
    }

    // MARK: - Editable Value

    private var valueField: some View {
        Group {
            if isEditing {
                TextField("", text: $editText)
                    .textFieldStyle(.plain)
                    .scaledFont(.subheadline, weight: .medium)
                    .monospacedDigit()
                    .multilineTextAlignment(.center)
                    .focused($textFieldFocused)
                    .onSubmit { commitEdit() }
                    .onChange(of: textFieldFocused) { _, focused in
                        if !focused { commitEdit() }
                    }
                    .frame(width: 52)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 5)
                    .background(Color.primary.opacity(0.07), in: RoundedRectangle(cornerRadius: 8))
            } else {
                Text(localized: displayText)
                    .scaledFont(.subheadline, weight: .medium)
                    .monospacedDigit()
                    .frame(width: 52)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 5)
                    .background(Color.primary.opacity(0.07), in: RoundedRectangle(cornerRadius: 8))
                    .onTapGesture {
                        guard !disabled else { return }
                        editText = intOnly ? "\(Int(value))" : String(format: "%.1f", value)
                        isEditing = true
                        textFieldFocused = true
                    }
            }
        }
    }

    private var displayText: String {
        if intOnly {
            return "\(Int(value))\(suffix)"
        } else {
            return "\(String(format: "%.1f", value))\(suffix)"
        }
    }

    private func commitEdit() {
        isEditing = false
        guard let parsed = Double(editText) else { return }
        let stepped = (parsed / step).rounded() * step
        value = min(max(stepped, range.lowerBound), range.upperBound)
    }

    // MARK: - Slider Track

    private var slider: some View {
        GeometryReader { geo in
            let width = geo.size.width
            let thumbSize: CGFloat = 20
            let trackHeight: CGFloat = 6
            let fraction = (value - range.lowerBound) / (range.upperBound - range.lowerBound)
            let clampedFraction = min(max(fraction, 0), 1)
            let thumbX = clampedFraction * (width - thumbSize) + thumbSize / 2

            ZStack(alignment: .leading) {
                Capsule()
                    .fill(Color(.separatorColor))
                    .frame(height: trackHeight)

                Capsule()
                    .fill(disabled ? Color(.separatorColor) : Brand.accent)
                    .frame(width: max(thumbX, 0), height: trackHeight)

                Circle()
                    .fill(.white)
                    .shadow(color: .black.opacity(0.18), radius: 2, x: 0, y: 1)
                    .frame(width: thumbSize, height: thumbSize)
                    .scaleEffect(isDragging ? 1.15 : 1.0)
                    .position(x: thumbX, y: geo.size.height / 2)
            }
            .frame(height: geo.size.height)
            .contentShape(Rectangle())
            .gesture(
                DragGesture(minimumDistance: 0)
                    .onChanged { drag in
                        guard !disabled else { return }
                        isDragging = true
                        let frac = (drag.location.x - thumbSize / 2) / (width - thumbSize)
                        let clamped = min(max(frac, 0), 1)
                        let raw = range.lowerBound + clamped * (range.upperBound - range.lowerBound)
                        let stepped = (raw / step).rounded() * step
                        value = min(max(stepped, range.lowerBound), range.upperBound)
                    }
                    .onEnded { _ in
                        isDragging = false
                    }
            )
            .animation(.easeOut(duration: 0.15), value: isDragging)
        }
        .frame(height: 24)
    }
}
