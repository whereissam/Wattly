import SwiftUI

/// Modern slider with colored fill track and round thumb.
struct StyledSlider: View {
    @Binding var value: Double
    let range: ClosedRange<Double>
    var step: Double = 1
    var tint: Color = .accentColor
    var disabled: Bool = false

    @State private var isDragging = false

    var body: some View {
        GeometryReader { geo in
            let width = geo.size.width
            let thumbSize: CGFloat = 20
            let trackHeight: CGFloat = 6
            let fraction = (value - range.lowerBound) / (range.upperBound - range.lowerBound)
            let clampedFraction = min(max(fraction, 0), 1)
            let thumbX = clampedFraction * (width - thumbSize) + thumbSize / 2

            ZStack(alignment: .leading) {
                // Background track
                Capsule()
                    .fill(Color(.separatorColor))
                    .frame(height: trackHeight)

                // Filled track
                Capsule()
                    .fill(disabled ? Color(.separatorColor) : tint)
                    .frame(width: max(thumbX, 0), height: trackHeight)

                // Thumb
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
                        let fraction = (drag.location.x - thumbSize / 2) / (width - thumbSize)
                        let clamped = min(max(fraction, 0), 1)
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
        .opacity(disabled ? 0.4 : 1.0)
    }
}
