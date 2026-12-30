import SwiftUI
import os
import WattlyKit

private let logger = Logger(subsystem: BundleIDs.app, category: "MenuBarIcon")

// MARK: - Icon Style

/// Menu bar icon styles. Every style answers the same three questions at a
/// glance — how full the battery is, where the charge limit is, and what is
/// happening (charging, heat protection) — and differs only in shape and size.
enum MenuBarIconStyle: String, CaseIterable, Identifiable {
    /// The app icon's upright cell with its dotted limit line.
    case wattly = "Wattly"
    /// A sideways battery like macOS's own, with the limit marked.
    case battery = "Battery"
    /// Compact ring; a gap marks the limit.
    case ring = "Ring"
    /// Minimal bar; a tick marks the limit.
    case bar = "Bar"
    /// Just the percentage in a badge.
    case number = "Number"

    var id: String { rawValue }

    /// Reads the stored setting, mapping the retired SF Symbol styles to their
    /// closest drawn style.
    init(stored: String) {
        if let style = MenuBarIconStyle(rawValue: stored) { self = style; return }
        switch stored {
        case "Circle": self = .ring
        case "Battery Level", "Battery Bolt", "Limit Battery": self = .battery
        default: self = .wattly
        }
    }

    /// One line on what the style shows, under the picker.
    var summary: String {
        switch self {
        case .wattly: return "The Wattly cell: charge level, with a dotted line at your charge limit."
        case .battery: return "A sideways battery like the one macOS shows, with your charge limit marked."
        case .ring: return "A compact ring; the gap marks your charge limit."
        case .bar: return "A minimal bar; the tick marks your charge limit."
        case .number: return "Just the percentage. Outlined while charging."
        }
    }

    /// Symbol shown instead of the drawn icon while heat protection is active
    /// (or if drawing ever fails).
    static func fallbackSymbol(heatActive: Bool) -> String {
        heatActive ? "thermometer.sun.fill" : "battery.75percent"
    }
}

// MARK: - Drawn glyphs

/// Template images for the drawn menu bar styles. Everything is drawn in black
/// and marked as a template, so macOS tints it for light/dark menu bars; parts
/// that cross the battery fill are knocked out so they stay visible.
enum MenuBarGlyph {
    /// - Parameters:
    ///   - limit: the charge limit to mark, or nil when no limit is active.
    ///   - scale: 1 for the menu bar; larger for previews.
    /// - Returns: nil for SF Symbol styles and while heat protection is active
    ///   (the thermometer symbol is shown then).
    static func image(style: MenuBarIconStyle, percent: Int, limit: Int?,
                      isCharging: Bool, heatActive: Bool, scale: CGFloat = 1) -> NSImage? {
        guard !heatActive else { return nil }
        let level = CGFloat(max(0, min(percent, 100))) / 100
        let mark = limit.map { CGFloat(max(0, min($0, 100))) / 100 }
        let base = baseSize(style)
        let size = NSSize(width: base.width * scale, height: base.height * scale)

        let image = NSImage(size: size, flipped: true) { _ in
            guard let cg = NSGraphicsContext.current?.cgContext else { return false }
            cg.scaleBy(x: scale, y: scale)
            cg.setFillColor(NSColor.black.cgColor)
            cg.setStrokeColor(NSColor.black.cgColor)
            switch style {
            case .wattly: drawVertical(cg, level: level, mark: mark, charging: isCharging)
            case .battery: drawHorizontal(cg, level: level, mark: mark, charging: isCharging)
            case .ring: drawRing(cg, level: level, mark: mark, charging: isCharging)
            case .bar: drawBar(cg, level: level, mark: mark, charging: isCharging)
            case .number: drawNumber(cg, percent: percent, charging: isCharging)
            }
            return true
        }
        image.isTemplate = true
        image.accessibilityDescription = "Battery \(percent)%"
        return image
    }

    private static func baseSize(_ style: MenuBarIconStyle) -> NSSize {
        switch style {
        case .wattly: return NSSize(width: 15, height: 18)
        case .battery: return NSSize(width: 26, height: 16)
        case .ring: return NSSize(width: 18, height: 18)
        case .bar: return NSSize(width: 24, height: 14)
        case .number: return NSSize(width: 24, height: 15)
        }
    }

    /// A short solid line (limit ticks outside a battery body).
    private static func line(_ cg: CGContext, from a: CGPoint, to b: CGPoint, width: CGFloat = 1.4) {
        cg.saveGState()
        cg.setLineWidth(width)
        cg.setLineCap(.round)
        cg.move(to: a); cg.addLine(to: b); cg.strokePath()
        cg.restoreGState()
    }

    /// The limit line inside a battery: cut out of the fill when the fill reaches it,
    /// otherwise a dotted line across the empty part (the app icon's dotted line).
    private static func innerLimit(_ cg: CGContext, from a: CGPoint, to b: CGPoint, inFill: Bool) {
        cg.saveGState()
        if inFill {
            cg.setBlendMode(.destinationOut)
            cg.setLineWidth(1.3)
            cg.setLineCap(.butt)
        } else {
            cg.setLineWidth(1.2)
            cg.setLineCap(.round)
            cg.setLineDash(phase: 0, lengths: [0.01, 2.1])
        }
        cg.move(to: a); cg.addLine(to: b); cg.strokePath()
        cg.restoreGState()
    }

    private static func boltPath(center c: CGPoint, height h: CGFloat) -> CGPath {
        let w = h * 0.62
        let path = CGMutablePath()
        path.move(to: CGPoint(x: c.x + w * 0.12, y: c.y - h / 2))
        path.addLine(to: CGPoint(x: c.x - w / 2, y: c.y + h * 0.08))
        path.addLine(to: CGPoint(x: c.x - w * 0.02, y: c.y + h * 0.08))
        path.addLine(to: CGPoint(x: c.x - w * 0.12, y: c.y + h / 2))
        path.addLine(to: CGPoint(x: c.x + w / 2, y: c.y - h * 0.08))
        path.addLine(to: CGPoint(x: c.x + w * 0.02, y: c.y - h * 0.08))
        path.closeSubpath()
        return path
    }

    /// Solid bolt (on empty space).
    private static func bolt(_ cg: CGContext, center c: CGPoint, height h: CGFloat) {
        cg.addPath(boltPath(center: c, height: h)); cg.fillPath()
    }

    /// Bolt inside a battery: cut out where it overlaps the fill, solid where it
    /// is over the empty part, so it stays crisp at any level.
    private static func bolt(_ cg: CGContext, center c: CGPoint, height h: CGFloat, inner: CGRect, fill: CGRect) {
        let path = boltPath(center: c, height: h)
        cg.saveGState()
        cg.clip(to: fill)
        cg.setBlendMode(.destinationOut)
        cg.addPath(path); cg.fillPath()
        cg.restoreGState()
        cg.saveGState()
        let empty = CGMutablePath()
        empty.addRect(inner)
        empty.addRect(fill)
        cg.addPath(empty)
        cg.clip(using: .evenOdd)
        cg.addPath(path); cg.fillPath()
        cg.restoreGState()
    }

    /// The app icon: an upright cell with a cap, filled from the bottom, the limit marked across it.
    private static func drawVertical(_ cg: CGContext, level: CGFloat, mark: CGFloat?, charging: Bool) {
        let body = CGRect(x: 3.25, y: 2.75, width: 8.5, height: 14.5)
        cg.addPath(CGPath(roundedRect: CGRect(x: 5.5, y: 0.5, width: 4, height: 1.75),
                          cornerWidth: 0.6, cornerHeight: 0.6, transform: nil))
        cg.fillPath()
        cg.setLineWidth(1.5)
        cg.addPath(CGPath(roundedRect: body, cornerWidth: 2.6, cornerHeight: 2.6, transform: nil))
        cg.strokePath()
        let inner = body.insetBy(dx: 2, dy: 2)
        let fillH = inner.height * level
        let fill = CGRect(x: inner.minX, y: inner.maxY - fillH, width: inner.width, height: fillH)
        cg.addPath(CGPath(roundedRect: fill, cornerWidth: 1, cornerHeight: 1, transform: nil))
        cg.fillPath()
        if let mark {
            let y = inner.maxY - inner.height * mark
            line(cg, from: CGPoint(x: 0.7, y: y), to: CGPoint(x: 1.9, y: y))
            line(cg, from: CGPoint(x: 13.1, y: y), to: CGPoint(x: 14.3, y: y))
            if !charging {
                innerLimit(cg, from: CGPoint(x: inner.minX, y: y), to: CGPoint(x: inner.maxX, y: y),
                           inFill: mark < level)
            }
        }
        if charging {
            bolt(cg, center: CGPoint(x: inner.midX, y: inner.midY), height: 7.5, inner: inner, fill: fill)
        }
    }

    /// A sideways battery like macOS's own, with the limit marked across it.
    private static func drawHorizontal(_ cg: CGContext, level: CGFloat, mark: CGFloat?, charging: Bool) {
        let body = CGRect(x: 0.75, y: 2.75, width: 21.5, height: 10.5)
        cg.setLineWidth(1.4)
        cg.addPath(CGPath(roundedRect: body, cornerWidth: 3, cornerHeight: 3, transform: nil))
        cg.strokePath()
        cg.addPath(CGPath(roundedRect: CGRect(x: 23.2, y: 6, width: 1.8, height: 4),
                          cornerWidth: 0.8, cornerHeight: 0.8, transform: nil))
        cg.fillPath()
        let inner = body.insetBy(dx: 2, dy: 2)
        let fill = CGRect(x: inner.minX, y: inner.minY, width: inner.width * level, height: inner.height)
        cg.addPath(CGPath(roundedRect: fill, cornerWidth: 1.2, cornerHeight: 1.2, transform: nil))
        cg.fillPath()
        if let mark {
            let x = inner.minX + inner.width * mark
            line(cg, from: CGPoint(x: x, y: 0.7), to: CGPoint(x: x, y: 1.6))
            line(cg, from: CGPoint(x: x, y: 14.4), to: CGPoint(x: x, y: 15.3))
            if !charging {
                innerLimit(cg, from: CGPoint(x: x, y: inner.minY), to: CGPoint(x: x, y: inner.maxY),
                           inFill: mark < level)
            }
        }
        if charging {
            bolt(cg, center: CGPoint(x: inner.midX, y: inner.midY), height: 6.5, inner: inner, fill: fill)
        }
    }

    /// Progress ring from 12 o'clock with a small gap cut at the limit, bolt inside while charging.
    private static func drawRing(_ cg: CGContext, level: CGFloat, mark: CGFloat?, charging: Bool) {
        let c = CGPoint(x: 9, y: 9), r: CGFloat = 6.6
        cg.setLineWidth(2.2)
        cg.saveGState()
        cg.setAlpha(0.3)
        cg.addEllipse(in: CGRect(x: c.x - r, y: c.y - r, width: r * 2, height: r * 2))
        cg.strokePath()
        cg.restoreGState()
        if level > 0 {
            cg.setLineCap(.round)
            let start = -CGFloat.pi / 2
            cg.addArc(center: c, radius: r, startAngle: start, endAngle: start + 2 * .pi * level, clockwise: false)
            cg.strokePath()
        }
        if let mark {
            let a = -CGFloat.pi / 2 + 2 * .pi * mark
            let p1 = CGPoint(x: c.x + cos(a) * (r - 2), y: c.y + sin(a) * (r - 2))
            let p2 = CGPoint(x: c.x + cos(a) * (r + 2), y: c.y + sin(a) * (r + 2))
            cg.saveGState()
            cg.setBlendMode(.destinationOut)
            cg.setLineWidth(1.4)
            cg.move(to: p1); cg.addLine(to: p2); cg.strokePath()
            cg.restoreGState()
        }
        if charging {
            bolt(cg, center: c, height: 7)
        }
    }

    /// Minimal: a thin bar with a tick at the limit.
    private static func drawBar(_ cg: CGContext, level: CGFloat, mark: CGFloat?, charging: Bool) {
        let track = charging ? CGRect(x: 7.5, y: 4.75, width: 15.5, height: 4.5)
                             : CGRect(x: 1, y: 4.75, width: 22, height: 4.5)
        cg.saveGState()
        cg.setAlpha(0.3)
        cg.addPath(CGPath(roundedRect: track, cornerWidth: 2.25, cornerHeight: 2.25, transform: nil))
        cg.fillPath()
        cg.restoreGState()
        let fill = CGRect(x: track.minX, y: track.minY, width: max(track.height, track.width * level), height: track.height)
        cg.addPath(CGPath(roundedRect: fill, cornerWidth: 2.25, cornerHeight: 2.25, transform: nil))
        cg.fillPath()
        if let mark {
            let x = track.minX + track.width * mark
            cg.saveGState()
            cg.setBlendMode(.destinationOut)
            cg.fill(CGRect(x: x - 1.6, y: track.minY - 0.5, width: 3.2, height: track.height + 1))
            cg.restoreGState()
            cg.addPath(CGPath(roundedRect: CGRect(x: x - 0.7, y: 1, width: 1.4, height: 12),
                              cornerWidth: 0.7, cornerHeight: 0.7, transform: nil))
            cg.fillPath()
        }
        if charging {
            bolt(cg, center: CGPoint(x: 3.2, y: track.midY), height: 10)
        }
    }

    /// The percentage cut out of a filled badge; an outlined badge while charging.
    private static func drawNumber(_ cg: CGContext, percent: Int, charging: Bool) {
        let rect = CGRect(x: 0.75, y: 0.75, width: 22.5, height: 13.5)
        let shape = CGPath(roundedRect: rect, cornerWidth: 4, cornerHeight: 4, transform: nil)
        let text = NSAttributedString(string: "\(percent)", attributes: [
            .font: NSFont.monospacedDigitSystemFont(ofSize: percent >= 100 ? 9 : 10.5, weight: .bold),
            .foregroundColor: NSColor.black,
        ])
        let ts = text.size()
        let origin = CGPoint(x: rect.midX - ts.width / 2, y: rect.midY - ts.height / 2)
        if charging {
            cg.setLineWidth(1.4)
            cg.addPath(shape); cg.strokePath()
            text.draw(at: origin)
        } else {
            cg.addPath(shape); cg.fillPath()
            cg.saveGState()
            cg.setBlendMode(.destinationOut)
            text.draw(at: origin)
            cg.restoreGState()
        }
    }
}

// MARK: - Menu Bar Icon

/// Dynamic menu bar icon showing battery state.
/// Optionally displays percent and/or wattage text next to the icon.
struct MenuBarIcon: View {
    @ObservedObject var viewModel: AppViewModel

    var body: some View {
        let percent = viewModel.batteryStatus?.currentPercent ?? 0
        let isCharging = viewModel.batteryStatus?.isCharging ?? false
        let limitActive = viewModel.controlState?.isActive ?? false
        let heatActive = viewModel.controlState?.isHeatProtectionActive ?? false
        let style = viewModel.resolvedIconStyle
        let limit = viewModel.chargeControlEnabled ? viewModel.chargeLimitPercent : nil
        let glyph = MenuBarGlyph.image(style: style, percent: percent, limit: limit,
                                       isCharging: isCharging, heatActive: heatActive)
        let icon = MenuBarIconStyle.fallbackSymbol(heatActive: heatActive)

        let _ = logger.debug("""
            MenuBarIcon.body evaluated — \
            batteryStatus=\(viewModel.batteryStatus != nil ? "loaded" : "nil", privacy: .public), \
            percent=\(percent), isCharging=\(isCharging), \
            limitActive=\(limitActive), heatActive=\(heatActive), \
            icon=\(icon, privacy: .public), \
            showPercent=\(viewModel.showPercentInMenuBar), \
            showWatts=\(viewModel.showWattsInMenuBar)
            """)

        HStack(spacing: viewModel.menuBarItemSpacing) {
            if let glyph {
                Image(nsImage: glyph).renderingMode(.template)
            } else {
                Image(systemName: icon).font(.system(size: 14))
            }

            if viewModel.showMenuBarSparkline, viewModel.recentBatteryLevels.count >= 2 {
                MenuBarSparkline(levels: viewModel.recentBatteryLevels)
                    .frame(width: 26, height: 12)
            }

            if viewModel.showPercentInMenuBar {
                if viewModel.showHardwarePercent,
                   let raw = viewModel.batteryStatus?.rawPercent, raw != percent {
                    Text("\(percent)%(\(raw)%)")
                        .font(.system(size: 11, weight: .medium).monospacedDigit())
                } else {
                    Text("\(percent)%")
                        .font(.system(size: 11, weight: .medium).monospacedDigit())
                }
            }

            if viewModel.showWattsInMenuBar, let watts = viewModel.currentWatts {
                Text(String(format: "%.0fW", watts))
                    .font(.system(size: 11, weight: .medium).monospacedDigit())
            }
        }
    }
}

// MARK: - Menu Bar Sparkline

/// A tiny line chart of recent battery levels, drawn to fit the menu bar.
/// Auto-scales to the observed min/max so small changes stay visible.
struct MenuBarSparkline: View {
    let levels: [Int]

    var body: some View {
        Canvas { context, size in
            guard levels.count >= 2 else { return }

            let values = levels.map { Double($0) }
            let minV = values.min() ?? 0
            let maxV = values.max() ?? 100
            // Pad a flat series so it draws as a centered horizontal line.
            let span = max(maxV - minV, 1)
            let stepX = size.width / CGFloat(values.count - 1)
            let inset: CGFloat = 1.5
            let usableH = size.height - inset * 2

            func point(_ i: Int) -> CGPoint {
                let x = CGFloat(i) * stepX
                let norm = (values[i] - minV) / span      // 0…1, higher = fuller
                let y = inset + usableH * (1 - norm)       // invert: top = full
                return CGPoint(x: x, y: y)
            }

            var path = Path()
            path.move(to: point(0))
            for i in 1..<values.count { path.addLine(to: point(i)) }

            context.stroke(
                path,
                with: .color(.primary),
                style: StrokeStyle(lineWidth: 1.2, lineCap: .round, lineJoin: .round)
            )

            // Dot on the latest sample for emphasis.
            let last = point(values.count - 1)
            let dot = Path(ellipseIn: CGRect(x: last.x - 1.5, y: last.y - 1.5, width: 3, height: 3))
            context.fill(dot, with: .color(.primary))
        }
        .accessibilityHidden(true)
    }
}
