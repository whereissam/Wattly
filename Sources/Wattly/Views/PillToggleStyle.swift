import SwiftUI

/// iOS-style pill/switch toggle for a modern look instead of the default macOS checkbox.
struct PillToggleStyle: ToggleStyle {
    var tint: Color = .green

    func makeBody(configuration: Configuration) -> some View {
        HStack {
            configuration.label
            Spacer()
            ZStack(alignment: configuration.isOn ? .trailing : .leading) {
                Capsule()
                    .fill(configuration.isOn
                          ? AnyShapeStyle(Brand.accentFill)
                          : AnyShapeStyle(Color.primary.opacity(0.14)))
                    .overlay(Capsule().strokeBorder(.white.opacity(configuration.isOn ? 0.18 : 0.06), lineWidth: 1))
                    .frame(width: 38, height: 22)

                Circle()
                    .fill(.white)
                    .shadow(color: .black.opacity(0.15), radius: 1, x: 0, y: 1)
                    .frame(width: 18, height: 18)
                    .padding(2)
            }
            .animation(.easeInOut(duration: 0.15), value: configuration.isOn)
        }
        .contentShape(Rectangle())
        .onTapGesture {
            configuration.isOn.toggle()
        }
    }
}

extension ToggleStyle where Self == PillToggleStyle {
    static var pill: PillToggleStyle { PillToggleStyle() }
    static func pill(tint: Color) -> PillToggleStyle { PillToggleStyle(tint: tint) }
}
