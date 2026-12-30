import SwiftUI
import UIKit

/// iPhone or iPad: picks the right wording and battery fallback.
@MainActor
enum Device {
    static let isPad = UIDevice.current.userInterfaceIdiom == .pad
    static func text(_ phone: LocalizedStringKey, _ pad: LocalizedStringKey) -> LocalizedStringKey { isPad ? pad : phone }
}

extension View {
    /// Keeps cards a readable width on iPad instead of stretching edge to edge.
    func readableWidth() -> some View {
        frame(maxWidth: 720).frame(maxWidth: .infinity)
    }
}

enum Palette {
    static let bg = Color(red: 0.055, green: 0.063, blue: 0.075)
    static let card = Color(red: 0.094, green: 0.106, blue: 0.125)
    static let cardHigh = Color(red: 0.133, green: 0.149, blue: 0.176)
    static let lime = Color(red: 0.784, green: 0.961, blue: 0.376)
    static let amber = Color(red: 1, green: 0.71, blue: 0.28)
    static let sky = Color(red: 0.43, green: 0.78, blue: 1)
    static let dim = Color(red: 0.54, green: 0.57, blue: 0.61)
}

struct CardBox<Content: View>: View {
    var title: LocalizedStringKey?
    @ViewBuilder var content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            if let title {
                Text(title).font(.caption.weight(.semibold)).textCase(.uppercase).kerning(1).foregroundStyle(Palette.dim)
            }
            content
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(16)
        .background(Palette.card, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
    }
}

/// Label and value on one line when they fit; label above value when they don't
/// (large Dynamic Type, long values).
struct KV: View {
    let label: LocalizedStringKey
    let value: String
    var body: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 12) {
                Text(label).foregroundStyle(Palette.dim).lineLimit(1).fixedSize()
                Spacer(minLength: 0)
                Text(verbatim: value).fontWeight(.medium).lineLimit(1).fixedSize()
            }
            VStack(alignment: .leading, spacing: 2) {
                Text(label).foregroundStyle(Palette.dim)
                Text(verbatim: value).fontWeight(.medium).fixedSize(horizontal: false, vertical: true)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .font(.subheadline)
    }
}

struct Pill: View {
    let text: Text
    var body: some View {
        text.font(.footnote).padding(.horizontal, 12).padding(.vertical, 6)
            .background(Palette.cardHigh, in: Capsule())
    }
}

enum Fmt {
    static func watts(_ w: Double?) -> String {
        guard let w, w.isFinite, abs(w) < 100_000 else { return "—" }
        return abs(w) >= 10 ? String(format: "%.1f W", w) : String(format: "%.2f W", w)
    }
    static func minutes(_ m: Double?) -> String {
        // Values come from the network too: reject anything that would trap in Int().
        guard let m, m.isFinite, m > 0, m < 100_000 else { return "—" }
        let mm = Int(m.rounded())
        return mm >= 60 ? "\(mm / 60) h \(mm % 60) min" : "\(mm) min"
    }
}
