import SwiftUI
import AidenteKit

/// Animated power flow diagram: AC Adapter → System → Battery.
struct PowerFlowView: View {
    let data: PowerFlowData

    @State private var phase: CGFloat = 0

    var body: some View {
        HStack(spacing: 0) {
            nodeView(icon: "powerplug.fill", label: "AC",
                     watts: data.direction != .discharging ? data.adapterWatts : 0,
                     active: data.direction != .discharging)
                .frame(width: 54)

            flowLine(
                active: data.direction != .discharging && data.adapterWatts > 0.1,
                reversed: false
            )

            nodeView(icon: "desktopcomputer", label: "System",
                     watts: data.systemWatts,
                     active: true)
                .frame(width: 54)

            flowLine(
                active: data.batteryWatts > 0.1,
                reversed: data.direction == .discharging
            )

            nodeView(icon: "battery.100percent", label: "Battery",
                     watts: data.batteryWatts,
                     active: data.batteryWatts > 0.1)
                .frame(width: 54)
        }
        .frame(height: 70)
        .onAppear {
            withAnimation(.linear(duration: 1.5).repeatForever(autoreverses: false)) {
                phase = 20
            }
        }
    }

    private var flowColor: Color {
        switch data.direction {
        case .charging: return .green
        case .discharging: return .orange
        case .idle: return .gray
        }
    }

    private func nodeView(icon: String, label: String, watts: Double, active: Bool) -> some View {
        VStack(spacing: 3) {
            Image(systemName: icon)
                .font(.system(size: 18))
                .foregroundStyle(active ? flowColor : Color.gray.opacity(0.4))
            Text(label)
                .font(.system(size: 9))
                .foregroundStyle(.secondary)
            if watts > 0.1 {
                Text(String(format: "%.1fW", watts))
                    .font(.system(size: 9, weight: .medium, design: .monospaced))
                    .foregroundStyle(flowColor)
            } else {
                Text(" ")
                    .font(.system(size: 9))
            }
        }
    }

    private func flowLine(active: Bool, reversed: Bool) -> some View {
        GeometryReader { geo in
            let midY = geo.size.height / 2

            Path { p in
                p.move(to: CGPoint(x: 4, y: midY))
                p.addLine(to: CGPoint(x: geo.size.width - 4, y: midY))
            }
            .stroke(
                active ? flowColor : .gray.opacity(0.3),
                style: StrokeStyle(
                    lineWidth: active ? 2 : 1,
                    dash: active ? [6, 4] : [2, 6],
                    dashPhase: reversed ? phase : -phase
                )
            )

            if active {
                let tipX = reversed ? CGFloat(8) : geo.size.width - 8
                let dir: CGFloat = reversed ? 1 : -1
                Path { p in
                    p.move(to: CGPoint(x: tipX, y: midY))
                    p.addLine(to: CGPoint(x: tipX + dir * 5, y: midY - 3))
                    p.move(to: CGPoint(x: tipX, y: midY))
                    p.addLine(to: CGPoint(x: tipX + dir * 5, y: midY + 3))
                }
                .stroke(flowColor, lineWidth: 1.5)
            }
        }
    }
}
