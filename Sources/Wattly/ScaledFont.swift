import SwiftUI

// MARK: - Font Scale Environment Key

private struct FontScaleKey: EnvironmentKey {
    static let defaultValue: CGFloat = 1.0
}

extension EnvironmentValues {
    var fontScale: CGFloat {
        get { self[FontScaleKey.self] }
        set { self[FontScaleKey.self] = newValue }
    }
}

// MARK: - Scaled Font Modifier

/// Applies a scaled font based on the `fontScale` environment value.
/// Replaces `.font(.caption)` etc. since `.dynamicTypeSize()` is a no-op on macOS.
private struct ScaledFontModifier: ViewModifier {
    @Environment(\.fontScale) private var scale

    let style: Font.TextStyle?
    let size: CGFloat?
    let weight: Font.Weight?
    let design: Font.Design?
    let monospacedDigit: Bool

    func body(content: Content) -> some View {
        content.font(scaledFont)
    }

    private var scaledFont: Font {
        let baseSize: CGFloat
        if let size {
            baseSize = size
        } else if let style {
            baseSize = Self.baseSize(for: style)
        } else {
            baseSize = 13
        }

        let scaled = baseSize * scale
        var font: Font

        if let design {
            font = .system(size: scaled, weight: weight ?? .regular, design: design)
        } else if let weight {
            font = .system(size: scaled, weight: weight)
        } else if let style {
            // Use system style and override size
            font = .system(size: scaled)
            // Approximate style weight
            switch style {
            case .headline: font = .system(size: scaled, weight: .semibold)
            case .subheadline: font = .system(size: scaled)
            default: font = .system(size: scaled)
            }
        } else {
            font = .system(size: scaled)
        }

        if monospacedDigit {
            font = font.monospacedDigit()
        }

        return font
    }

    static func baseSize(for style: Font.TextStyle) -> CGFloat {
        switch style {
        case .largeTitle: return 26
        case .title: return 22
        case .title2: return 17
        case .title3: return 15
        case .headline: return 13
        case .subheadline: return 11
        case .body: return 13
        case .callout: return 12
        case .footnote: return 10
        case .caption: return 10
        case .caption2: return 9
        @unknown default: return 13
        }
    }
}

// MARK: - View Extension

extension View {
    /// Scaled replacement for `.font(.caption)` etc.
    func scaledFont(_ style: Font.TextStyle, weight: Font.Weight? = nil, monospacedDigit: Bool = false) -> some View {
        modifier(ScaledFontModifier(style: style, size: nil, weight: weight, design: nil, monospacedDigit: monospacedDigit))
    }

    /// Scaled replacement for `.font(.system(size:weight:design:))`.
    func scaledFont(size: CGFloat, weight: Font.Weight? = nil, design: Font.Design? = nil, monospacedDigit: Bool = false) -> some View {
        modifier(ScaledFontModifier(style: nil, size: size, weight: weight, design: design, monospacedDigit: monospacedDigit))
    }
}

// MARK: - Runtime-localized text

extension Text {
    /// Text for a `String` that may be a localization key, e.g. a title passed
    /// into a shared component as a plain String. Looks it up in Localizable;
    /// falls back to the string itself (dynamic data such as device names).
    ///
    /// Rendered verbatim: no Markdown, so device-supplied text (USB product
    /// names, adapter names) can never turn into links or styled text.
    init(localized string: String) {
        self.init(verbatim: Bundle.main.localizedString(forKey: string, value: string, table: nil))
    }
}
