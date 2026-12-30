import SwiftUI

/// Secondary capsule button: graphite fill with a hairline edge.
struct CapsuleButtonStyle: ButtonStyle {
    var small: Bool = false
    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaledFont(small ? .caption : .subheadline, weight: .medium)
            .padding(.horizontal, small ? 10 : 14)
            .padding(.vertical, small ? 5 : 7)
            .background(Capsule().fill(Color.primary.opacity(configuration.isPressed ? 0.12 : 0.07)))
            .overlay(Capsule().strokeBorder(Color.primary.opacity(0.10), lineWidth: 1))
            .contentShape(Capsule())
            .opacity(isEnabled ? 1 : 0.45)
    }
}

/// Primary capsule button: the brand green, for the one main action on a page or sheet.
struct ProminentCapsuleButtonStyle: ButtonStyle {
    var small: Bool = false
    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaledFont(small ? .caption : .subheadline, weight: .semibold)
            .foregroundStyle(Color.black.opacity(0.85))
            .padding(.horizontal, small ? 11 : 16)
            .padding(.vertical, small ? 5 : 7)
            .background(Capsule().fill(Brand.accentFill))
            .overlay(Capsule().strokeBorder(.white.opacity(0.2), lineWidth: 1))
            .contentShape(Capsule())
            .brightness(configuration.isPressed ? -0.08 : 0)
            .opacity(isEnabled ? 1 : 0.4)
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

extension ButtonStyle where Self == ProminentCapsuleButtonStyle {
    static var capsuleProminent: ProminentCapsuleButtonStyle { ProminentCapsuleButtonStyle() }
    static var capsuleProminentSmall: ProminentCapsuleButtonStyle { ProminentCapsuleButtonStyle(small: true) }
}

extension ButtonStyle where Self == DestructiveCapsuleButtonStyle {
    static var destructiveCapsule: DestructiveCapsuleButtonStyle { DestructiveCapsuleButtonStyle() }
    static var destructiveCapsuleSmall: DestructiveCapsuleButtonStyle { DestructiveCapsuleButtonStyle(small: true) }
}
