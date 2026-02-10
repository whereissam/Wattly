import SwiftUI
import AidenteKit

/// Animated power flow diagram: AC Adapter → System → Battery.
///
/// Three gradient-filled node circles connected by lines with animated
/// flowing particles showing the direction and magnitude of power flow.
struct PowerFlowView: View {
    let data: PowerFlowData

    @State private var particlePhase: CGFloat = 0

    var body: some View {
        HStack(spacing: 0) {
            nodeCircle(
                icon: "bolt.fill",
                label: "AC",
                watts: data.direction != .discharging ? data.adapterWatts : 0,
                active: data.direction != .discharging && data.adapterWatts > 0.1
            )

            connector(
                active: data.direction != .discharging && data.adapterWatts > 0.1,
                reversed: false
            )

            nodeCircle(
                icon: "laptopcomputer",
                label: "System",
                watts: data.systemWatts,
                active: true
            )

            connector(
                active: data.batteryWatts > 0.1,
                reversed: data.direction == .discharging
            )

            nodeCircle(
                icon: "battery.100percent",
                label: "Battery",
                watts: data.batteryWatts,
                active: data.batteryWatts > 0.1
            )
        }
        .frame(height: 80)
        .onAppear {
            withAnimation(.linear(duration: 1.8).repeatForever(autoreverses: false)) {
                particlePhase = 1
            }
        }
    }

    // MARK: - Colors

    private var accentColor: Color {
        switch data.direction {
        case .charging: return .green
        case .discharging: return .orange
        case .idle: return .gray
        }
    }

    private var gradientColors: [Color] {
        switch data.direction {
        case .charging: return [.green, .mint]
        case .discharging: return [.orange, .yellow]
        case .idle: return [.gray, .gray.opacity(0.6)]
        }
    }

    // MARK: - Node Circle

    private func nodeCircle(icon: String, label: String, watts: Double, active: Bool) -> some View {
        VStack(spacing: 4) {
            ZStack {
                // Glow when active
                if active {
                    Circle()
                        .fill(accentColor.opacity(0.25))
                        .frame(width: 40, height: 40)
                        .blur(radius: 6)
                }

                // Background circle
                Circle()
                    .fill(
                        active
                            ? LinearGradient(colors: gradientColors, startPoint: .topLeading, endPoint: .bottomTrailing)
                            : LinearGradient(colors: [.gray.opacity(0.15), .gray.opacity(0.08)], startPoint: .topLeading, endPoint: .bottomTrailing)
                    )
                    .frame(width: 34, height: 34)

                // Icon
                Image(systemName: icon)
                    .scaledFont(size: 15, weight: .semibold)
                    .foregroundStyle(active ? .white : .secondary)
            }
            .frame(width: 44, height: 44)

            Text(label)
                .scaledFont(size: 9)
                .foregroundStyle(.secondary)

            if watts > 0.1 {
                Text(String(format: "%.1fW", watts))
                    .scaledFont(size: 9, weight: .medium, design: .monospaced)
                    .foregroundStyle(accentColor)
            } else {
                Text(" ")
                    .scaledFont(size: 9)
            }
        }
        .frame(width: 56)
    }

    // MARK: - Connector with Particles

    private func connector(active: Bool, reversed: Bool) -> some View {
        GeometryReader { geo in
            let midY = geo.size.height / 2 - 6 // align with node circle centers
            let lineStart: CGFloat = 4
            let lineEnd = geo.size.width - 4

            // Base line
            Path { p in
                p.move(to: CGPoint(x: lineStart, y: midY))
                p.addLine(to: CGPoint(x: lineEnd, y: midY))
            }
            .stroke(
                active ? accentColor.opacity(0.3) : Color.gray.opacity(0.15),
                lineWidth: active ? 2 : 1
            )

            if active {
                // Flowing particles
                let particleCount = 3
                ForEach(0..<particleCount, id: \.self) { i in
                    let offset = CGFloat(i) / CGFloat(particleCount)
                    let raw = (particlePhase + offset).truncatingRemainder(dividingBy: 1.0)
                    let t = reversed ? (1.0 - raw) : raw
                    let x = lineStart + t * (lineEnd - lineStart)

                    Circle()
                        .fill(accentColor)
                        .frame(width: 5, height: 5)
                        .shadow(color: accentColor.opacity(0.6), radius: 3)
                        .position(x: x, y: midY)
                }

                // Arrow at destination end
                let tipX = reversed ? lineStart + 4 : lineEnd - 4
                let dir: CGFloat = reversed ? 1 : -1
                Path { p in
                    p.move(to: CGPoint(x: tipX, y: midY))
                    p.addLine(to: CGPoint(x: tipX + dir * 5, y: midY - 3.5))
                    p.move(to: CGPoint(x: tipX, y: midY))
                    p.addLine(to: CGPoint(x: tipX + dir * 5, y: midY + 3.5))
                }
                .stroke(accentColor, style: StrokeStyle(lineWidth: 1.5, lineCap: .round))
            }
        }
    }
}
