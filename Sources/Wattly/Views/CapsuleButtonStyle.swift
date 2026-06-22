import SwiftUI

/// Modern capsule button with quaternary background.
struct CapsuleButtonStyle: ButtonStyle {
    var small: Bool = false

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaledFont(small ? .caption : .subheadline, weight: .medium)
            .padding(.horizontal, small ? 10 : 14)
            .padding(.vertical, small ? 5 : 7)
            .background(
                configuration.isPressed
                    ? AnyShapeStyle(.quaternary.opacity(0.6))
                    : AnyShapeStyle(.quaternary),
                in: Capsule()
            )
            .contentShape(Capsule())
            .opacity(configuration.isPressed ? 0.8 : 1.0)
    }
}

/// Destructive capsule button with red tint.
struct DestructiveCapsuleButtonStyle: ButtonStyle {
    var small: Bool = false

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaledFont(small ? .caption : .subheadline, weight: .medium)
            .foregroundStyle(.red)
            .padding(.horizontal, small ? 10 : 14)
            .padding(.vertical, small ? 5 : 7)
            .background(
                configuration.isPressed
                    ? AnyShapeStyle(.red.opacity(0.08))
                    : AnyShapeStyle(.red.opacity(0.12)),
                in: Capsule()
            )
            .contentShape(Capsule())
            .opacity(configuration.isPressed ? 0.8 : 1.0)
    }
}

extension ButtonStyle where Self == CapsuleButtonStyle {
    static var capsule: CapsuleButtonStyle { CapsuleButtonStyle() }
    static var capsuleSmall: CapsuleButtonStyle { CapsuleButtonStyle(small: true) }
}

extension ButtonStyle where Self == DestructiveCapsuleButtonStyle {
    static var destructiveCapsule: DestructiveCapsuleButtonStyle { DestructiveCapsuleButtonStyle() }
    static var destructiveCapsuleSmall: DestructiveCapsuleButtonStyle { DestructiveCapsuleButtonStyle(small: true) }
}
