import SwiftUI

extension ExitState {
    var accent: Color {
        switch self {
        case .us: return Color(red: 0.51, green: 0.93, blue: 0.77)
        case .foreign: return Color(red: 1.00, green: 0.78, blue: 0.44)
        case .offline: return Color(red: 1.00, green: 0.66, blue: 0.62)
        case .unknown: return Color(red: 0.74, green: 0.82, blue: 0.91)
        }
    }
}

extension Reading {
    var regionName: String {
        guard !country.isEmpty else { return state.title }
        return Locale(identifier: "en").localizedString(forRegionCode: country) ?? country
    }
}

struct EgressBackdrop: View {
    let state: ExitState

    var body: some View {
        GeometryReader { bounds in
            ZStack(alignment: .trailing) {
                LinearGradient(colors: [Color(red: 0.045, green: 0.12, blue: 0.16),
                                        Color(red: 0.085, green: 0.21, blue: 0.25)],
                               startPoint: .bottomLeading, endPoint: .topTrailing)
                GlobeGrid()
                    .stroke(state.accent.opacity(0.16), lineWidth: 0.8)
                    .frame(width: bounds.size.height * 1.65, height: bounds.size.height * 1.65)
                    .rotationEffect(.degrees(-22))
                    .offset(x: bounds.size.height * 0.54, y: -bounds.size.height * 0.12)
                    .accessibilityHidden(true)
            }
            .frame(width: bounds.size.width, height: bounds.size.height)
            .clipped()
        }
    }
}

private struct GlobeGrid: Shape {
    func path(in rect: CGRect) -> Path {
        let radius = min(rect.width, rect.height) / 2
        let center = CGPoint(x: rect.midX, y: rect.midY)
        var path = Path()
        path.addEllipse(in: CGRect(x: center.x - radius, y: center.y - radius, width: 2 * radius, height: 2 * radius))
        for width in [0.32, 0.64] {
            path.addEllipse(in: CGRect(x: center.x - radius * width, y: center.y - radius,
                                       width: 2 * radius * width, height: 2 * radius))
        }
        for latitude in [-0.65, -0.33, 0, 0.33, 0.65] {
            let y = center.y + radius * latitude
            let span = radius * sqrt(1 - latitude * latitude)
            path.move(to: CGPoint(x: center.x - span, y: y))
            path.addQuadCurve(to: CGPoint(x: center.x + span, y: y),
                              control: CGPoint(x: center.x, y: y + radius * 0.20))
        }
        return path
    }
}

struct EgressSummary: View {
    let reading: Reading
    var expired = false
    var compact = false
    var fullColor = true

    var body: some View {
        let state = expired ? ExitState.unknown : reading.state
        let waiting = reading.source == "Waiting for first check"
        let title = expired ? "Awaiting update" : waiting ? "Checking exit…" : reading.regionName
        VStack(alignment: .leading, spacing: compact ? 3 : 5) {
            Label {
                Text(state == .foreign ? "Non-US exit" : "Public exit")
            } icon: {
                Image(systemName: state.symbol)
                    .foregroundStyle(fullColor ? state.accent : .primary)
            }
            .font(.system(size: compact ? 10 : 12, weight: .semibold))
            Text(title)
                .font(.system(size: compact ? 20 : 27, weight: .semibold, design: .rounded))
                .lineLimit(2).minimumScaleFactor(0.8)
            if !reading.ip.isEmpty {
                Text(verbatim: reading.ip.replacingOccurrences(of: ":", with: ":\u{200B}"))
                    .font(.system(size: compact ? 10 : 13, weight: .medium, design: .monospaced))
                    .foregroundStyle(fullColor ? state.accent : .primary)
                    .lineLimit(compact ? 3 : 2).minimumScaleFactor(0.86)
                    .privacySensitive()
                    .accessibilityLabel("Public IP \(reading.ip)")
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .foregroundStyle(fullColor ? Color.white : .primary)
    }
}
