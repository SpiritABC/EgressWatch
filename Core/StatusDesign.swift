import SwiftUI

extension Reading {
    var regionName: String {
        guard !country.isEmpty else { return state.title }
        return Locale(identifier: "en").localizedString(forRegionCode: country) ?? country
    }
}

struct EgressSurface: View {
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        scheme == .dark ? Color(red: 0.145, green: 0.148, blue: 0.146)
                        : Color(red: 0.996, green: 0.994, blue: 0.986)
    }
}

enum EgressPanelSize { case dashboard, medium, small }

struct PublicIPAddress: View {
    let reading: Reading
    let size: EgressPanelSize
    var fullColor = true

    var body: some View {
        let waiting = reading.source == "Waiting for first check"
        let value = reading.ip.isEmpty ? (waiting ? "Checking…" : reading.state.title) : reading.ip
        let ipv6 = reading.ip.contains(":")
        let small = size == .small
        let dashboard = size == .dashboard
        // Keep the dashboard address directly copyable; narrow cards wrap at whole IPv6 groups.
        let wrapped = ipv6 && !dashboard ? value.replacingOccurrences(of: ":", with: ":\u{200B}") : value
        let points: CGFloat = ipv6 ? (dashboard ? 22 : small ? 12 : 16) : (dashboard ? 43 : small ? 20 : 28)
        Text(verbatim: wrapped)
            .font(.system(size: points, weight: .medium).monospacedDigit())
            .tracking(ipv6 ? -0.35 : dashboard ? -1.6 : -0.7)
            .foregroundStyle(fullColor ? Color.white : .primary)
            .shadow(color: fullColor ? .black.opacity(0.35) : .clear, radius: 1)
            .lineLimit(ipv6 && !dashboard ? (small ? 3 : 2) : 1)
            .minimumScaleFactor(dashboard ? 0.80 : 0.70)
            .privacySensitive()
            .accessibilityLabel(reading.ip.isEmpty ? value : "Public IP \(reading.ip)")
    }
}

struct ExitLocation: View {
    let reading: Reading
    var expired = false
    var compact = false
    var fullColor = true
    @Environment(\.colorScheme) private var scheme

    private var tint: Color {
        guard fullColor else { return .primary }
        if expired { return Color.white.opacity(0.83) }
        switch reading.state {
        case .us: return Color(red: 0.67, green: 0.98, blue: 0.85)
        case .foreign: return Color(red: 1, green: 0.85, blue: 0.60)
        case .offline: return Color(red: 1, green: 0.75, blue: 0.70)
        case .unknown: return Color.white.opacity(0.83)
        }
    }

    var body: some View {
        if expired || !reading.country.isEmpty {
            HStack(spacing: 5) {
                if expired || reading.state == .foreign {
                    Image(systemName: expired ? "clock" : "exclamationmark.triangle.fill")
                        .font(.system(size: compact ? 8 : 10))
                } else {
                    Circle().fill(tint).frame(width: 5, height: 5)
                }
                Text(expired ? "Awaiting update" : reading.regionName)
                    .lineLimit(1)
                if reading.state == .foreign && !compact && !expired { Text("· Outside US") }
            }
            .font(.system(size: compact ? 10 : 11, weight: .semibold))
            .foregroundStyle(tint)
            .padding(.horizontal, compact ? 6 : 8).padding(.vertical, 3)
            .background(tint.opacity(scheme == .dark ? 0.14 : 0.09), in: Capsule())
        }
    }
}

struct EgressSummary: View {
    let reading: Reading
    var expired = false
    var size: EgressPanelSize = .medium
    var fullColor = true

    var body: some View {
        let small = size == .small
        VStack(alignment: .leading, spacing: small ? 5 : 7) {
            Label(expired ? "Last known IP" : "Public IP", systemImage: "globe")
                .font(.system(size: small ? 10 : 12, weight: .medium))
                .foregroundStyle(fullColor ? Color.white.opacity(0.82) : .secondary)
            PublicIPAddress(reading: reading, size: size, fullColor: fullColor)
                .contentTransition(.numericText())
            ExitLocation(reading: reading, expired: expired, compact: small, fullColor: fullColor)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// The host supplies time only while visible. WidgetKit supplies one sample date per update.
struct GlobeArtwork: View {
    var seconds: Double = 0
    var checkProgress: Double? = nil
    var monochrome = false
    var interrupted = false
    var sampleDate: Date? = nil
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var frameTime: Double {
        guard !reduceMotion else { return 0 }
        if let sampleDate { return sampleDate.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: 71) }
        return seconds
    }

    var body: some View {
        ZStack {
            LinearGradient(colors: [Color(red: 0.036, green: 0.071, blue: 0.125),
                                    Color(red: 0.063, green: 0.122, blue: 0.198),
                                    Color(red: 0.091, green: 0.188, blue: 0.254)],
                           startPoint: .bottomLeading, endPoint: .topTrailing)
            Canvas { context, size in
                let compact = size.width < 210
                let card = size.width < 420
                let scale = min(size.height / 142, size.width / (compact ? 263 : card ? 385 : 475))
                let origin = CGPoint(x: size.width - (compact ? 32 : card ? 44 : 101) * scale,
                                     y: size.height * (compact ? 0.24 : card ? 0.28 : 0.44))
                context.translateBy(x: origin.x, y: origin.y)
                context.scaleBy(x: scale, y: scale)
                context.opacity = compact ? 0.57 : card ? 0.80 : 1
                let relay = RelayScene(time: frameTime, interrupted: interrupted)
                relay.draw(in: context, progress: reduceMotion ? nil : checkProgress, showTerminal: !card)
            }
            .id(reduceMotion ? nil : sampleDate)
            .transition(reduceMotion ? .identity : .opacity)
            .animation(reduceMotion ? nil : .easeOut(duration: 0.42), value: sampleDate)
            GeometryReader { proxy in
                let card = proxy.size.width < 420
                let ink = Color(red: 0.036, green: 0.068, blue: 0.122)
                LinearGradient(stops: [.init(color: ink.opacity(0.90), location: 0),
                                       .init(color: ink.opacity(0.55), location: card ? 0.49 : 0.48),
                                       .init(color: .clear, location: card ? 0.83 : 0.65)],
                               startPoint: .leading, endPoint: .trailing)
                if card {
                    LinearGradient(stops: [.init(color: .clear, location: 0.36),
                                           .init(color: ink.opacity(0.38), location: 0.62),
                                           .init(color: ink.opacity(0.94), location: 1)],
                                   startPoint: .top, endPoint: .bottom)
                }
            }
        }
        .clipped()
        .saturation(monochrome ? 0 : 1)
        .accessibilityHidden(true)
        .allowsHitTesting(false)
    }
}

/// An illustrative relay and two packet lanes. Their geometry carries no geographic routing data.
private struct RelayScene {
    let time: Double
    let interrupted: Bool
    private let ice = Color(red: 0.45, green: 0.93, blue: 0.99)
    private let brass = Color(red: 1.0, green: 0.67, blue: 0.47)
    private var signal: Color { interrupted ? brass : ice }

    func draw(in context: GraphicsContext, progress: Double?, showTerminal: Bool) {
        let field = CGRect(x: -168, y: -100, width: 335, height: 202)
        context.fill(Path(field), with: .radialGradient(
            Gradient(colors: [signal.opacity(0.21), signal.opacity(0.045), .clear]),
            center: CGPoint(x: 8, y: -6), startRadius: 1, endRadius: 88))

        var lattice = Path()
        for row in -3...4 {
            for column in -9...8 {
                let x = CGFloat(column * 15 + (row.isMultiple(of: 2) ? 0 : 7))
                let y = CGFloat(14 + row * 9)
                lattice.addEllipse(in: CGRect(x: x, y: y, width: 1.2, height: 0.8))
            }
        }
        context.fill(lattice, with: .color(ice.opacity(0.25)))
        // Opposing traces meet the actual ports of the illustrated relay.
        drawLane(in: context, start: CGPoint(x: -146, y: 45), bend: CGPoint(x: -89, y: -3),
                 end: CGPoint(x: -38, y: 26), phase: time / 5.2 + 0.62, color: ice)
        drawLane(in: context, start: CGPoint(x: 123, y: -23), bend: CGPoint(x: 79, y: 26),
                 end: CGPoint(x: 38, y: 26), phase: time / 6.4 + 0.29, color: brass, broken: interrupted)

        if showTerminal {
            let panel = Path(roundedRect: CGRect(x: -159, y: 36, width: 13, height: 8),
                             cornerRadius: 1.25)
            context.fill(panel, with: .color(Color(red: 0.052, green: 0.12, blue: 0.17)))
            context.stroke(panel, with: .color(ice.opacity(0.68)), lineWidth: 0.9)
            var foot = Path()
            foot.move(to: CGPoint(x: -161, y: 46))
            foot.addLine(to: CGPoint(x: -144.5, y: 46))
            context.stroke(foot, with: .color(ice.opacity(0.76)), style: StrokeStyle(lineWidth: 1.2, lineCap: .round))
        }
        drawDock(in: context)
        drawGlobe(in: context)

        if let progress, (0..<1).contains(progress) {
            let width = 44 + 43 * progress
            let rim = Path(ellipseIn: CGRect(x: -width, y: 20 - width * 0.35,
                                              width: width * 2, height: width * 0.7))
            context.stroke(rim, with: .color(signal.opacity(0.78 * (1 - progress))), lineWidth: 1.5)
        }
    }

    private func drawLane(in context: GraphicsContext, start: CGPoint, bend: CGPoint, end: CGPoint,
                          phase: Double, color: Color, broken: Bool = false) {
        var trace = Path()
        trace.move(to: start)
        trace.addQuadCurve(to: end, control: bend)
        context.stroke(trace, with: .color(color.opacity(0.10)), lineWidth: 3.6)
        context.stroke(trace, with: .color(color.opacity(0.64)),
                       style: StrokeStyle(lineWidth: 0.95, lineCap: .round, dash: broken ? [3, 5] : []))
        var lower = context
        lower.translateBy(x: 0, y: 4.5)
        lower.stroke(trace, with: .color(color.opacity(0.27)), lineWidth: 0.65)
        guard !broken else { return }
        let t = phase - floor(phase)
        func point(_ fraction: Double) -> CGPoint {
            let u = 1 - fraction
            return CGPoint(x: u*u*start.x + 2*u*fraction*bend.x + fraction*fraction*end.x,
                           y: u*u*start.y + 2*u*fraction*bend.y + fraction*fraction*end.y)
        }
        let packet = point(t)
        var trail = Path()
        trail.move(to: point(max(0, t-0.085)))
        trail.addLine(to: packet)
        context.stroke(trail, with: .color(color.opacity(0.9)), style: StrokeStyle(lineWidth: 1.8, lineCap: .round))
        light(in: context, at: packet, radius: 5.0, color: color)
    }

    private func drawDock(in context: GraphicsContext) {
        func deck(_ y: CGFloat, _ width: CGFloat) -> Path {
            let depth = width * 0.40
            return polygon([CGPoint(x: -width, y: y), CGPoint(x: -width*0.45, y: y-depth),
                            CGPoint(x: width*0.45, y: y-depth), CGPoint(x: width, y: y),
                            CGPoint(x: width*0.45, y: y+depth), CGPoint(x: -width*0.45, y: y+depth)])
        }
        let navy = Color(red: 0.056, green: 0.105, blue: 0.151)
        let graphite = Color(red: 0.112, green: 0.194, blue: 0.235)
        let base = deck(33, 44)
        context.fill(base, with: .color(navy))
        context.stroke(base, with: .color(ice.opacity(0.30)), lineWidth: 0.9)
        let front = polygon([CGPoint(x: -43, y: 21), CGPoint(x: -19, y: 38), CGPoint(x: 19, y: 38),
                             CGPoint(x: 43, y: 21), CGPoint(x: 43, y: 29), CGPoint(x: 19, y: 46),
                             CGPoint(x: -19, y: 46), CGPoint(x: -43, y: 29)])
        context.fill(front, with: .linearGradient(Gradient(colors: [graphite, navy, graphite]),
                                                  startPoint: CGPoint(x: -44, y: 25), endPoint: CGPoint(x: 44, y: 25)))
        context.stroke(front, with: .color(ice.opacity(0.33)), lineWidth: 0.65)
        let top = deck(21, 43)
        context.fill(top, with: .linearGradient(Gradient(colors: [graphite, navy, graphite]),
                                                startPoint: CGPoint(x: -42, y: 11), endPoint: CGPoint(x: 40, y: 35)))
        context.stroke(top, with: .color(signal.opacity(0.87)), lineWidth: 1.05)
        context.stroke(deck(21, 35), with: .color(signal.opacity(0.32)), lineWidth: 0.65)
        var aperture = Path()
        aperture.move(to: CGPoint(x: -9, y: 41.3))
        aperture.addLine(to: CGPoint(x: 8, y: 41.3))
        context.stroke(aperture, with: .color(signal.opacity(0.62)), style: StrokeStyle(lineWidth: 1.3, lineCap: .round))
        light(in: context, at: CGPoint(x: 11.4, y: 41.3), radius: 2.2, color: signal)
    }

    private func drawGlobe(in context: GraphicsContext) {
        let radius = 30.5
        let cy = -14 + sin(time * 0.75) * 1.3
        let center = CGPoint(x: 0, y: cy)
        let disk = Path(ellipseIn: CGRect(x: -radius, y: cy-radius, width: 2*radius, height: 2*radius))
        let rim = CGPoint(x: -9, y: cy-radius)
        context.fill(disk, with: .radialGradient(Gradient(colors: [
            Color(red: 0.22, green: 0.55, blue: 0.62), Color(red: 0.10, green: 0.29, blue: 0.38),
            Color(red: 0.039, green: 0.118, blue: 0.19)
        ]), center: rim, startRadius: 0, endRadius: radius * 1.8))
        let longitude = -86.0 * .pi / 180 + time * 0.07
        let east = SIMD3(-sin(longitude), 0, cos(longitude))
        let north = SIMD3(-0.38*cos(longitude), 0.925, -0.38*sin(longitude))
        let front = SIMD3(0.925*cos(longitude), 0.38, 0.925*sin(longitude))
        var dots = Path()
        for point in GlobeLand.points where (point*front).sum() > 0.05 {
            let x = (point*east).sum(), y = (point*north).sum()
            let px = radius * (0.98*x + 0.18*y), py = cy + radius * (0.18*x - 0.98*y)
            dots.addEllipse(in: CGRect(x: px-0.40, y: py-0.40, width: 0.80, height: 0.80))
        }
        context.fill(dots, with: .color(Color(red: 0.70, green: 0.97, blue: 0.97)))
        context.stroke(disk, with: .linearGradient(Gradient(colors: [.white.opacity(0.93), ice.opacity(0.50), .clear]),
                                                  startPoint: rim, endPoint: CGPoint(x: radius, y: cy+radius)),
                       lineWidth: 0.85)

        // A canted orbit lends depth without passing into any of the dashboard controls.
        var orbit = context
        orbit.translateBy(x: center.x, y: center.y)
        orbit.rotate(by: .degrees(-23))
        let ellipse = CGRect(x: -42, y: -10, width: 84, height: 20)
        var near = Path()
        near.addArc(center: .zero, radius: 1, startAngle: .zero, endAngle: .degrees(180), clockwise: false,
                    transform: CGAffineTransform(scaleX: 42, y: 10))
        orbit.stroke(near, with: .color(brass.opacity(0.88)), lineWidth: 0.95)
        var far = orbit
        var outside = Path(CGRect(x: -52, y: -52, width: 104, height: 104))
        outside.addEllipse(in: CGRect(x: -radius, y: -radius, width: 2*radius, height: 2*radius))
        far.clip(to: outside, style: FillStyle(eoFill: true))
        far.stroke(Path(ellipseIn: ellipse), with: .color(brass.opacity(0.55)), lineWidth: 0.78)
        let angle = 0.9 + time * 0.46
        let satellite = CGPoint(x: 42*cos(angle), y: 10*sin(angle))
        if sin(angle) >= 0 || hypot(satellite.x, satellite.y) > radius {
            light(in: orbit, at: satellite, radius: 4.8, color: brass)
        }
    }

    private func polygon(_ vertices: [CGPoint]) -> Path {
        var path = Path()
        path.addLines(vertices)
        path.closeSubpath()
        return path
    }

    private func light(in context: GraphicsContext, at point: CGPoint, radius: CGFloat, color: Color) {
        let glow = Path(ellipseIn: CGRect(x: point.x-radius, y: point.y-radius, width: 2*radius, height: 2*radius))
        context.fill(glow, with: .radialGradient(Gradient(colors: [color, color.opacity(0.35), .clear]),
                                                 center: point, startRadius: 0, endRadius: radius))
        context.fill(Path(ellipseIn: CGRect(x: point.x-0.95, y: point.y-0.95, width: 1.9, height: 1.9)),
                     with: .color(.white))
    }
}
