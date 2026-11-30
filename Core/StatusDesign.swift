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

/// A clock-independent orthographic projection. WidgetKit uses a still rendering;
/// the two live app surfaces provide their elapsed time while their window is visible.
struct GlobeArtwork: View {
    var seconds: Double = 0
    var checkProgress: Double? = nil
    var monochrome = false

    var body: some View {
        Canvas { context, size in
            let compact = size.width < 210
            let radius = min(size.height * (compact ? 0.39 : 0.50), size.width * (compact ? 0.41 : 0.23))
            let center = CGPoint(x: size.width - radius * (compact ? 0.14 : 0.99),
                                 y: size.height * (compact ? 0.42 : 0.48))
            let whole = Path(CGRect(origin: .zero, size: size))
            context.fill(whole, with: .linearGradient(
                Gradient(colors: [Color(red: 0.028, green: 0.071, blue: 0.12),
                                  Color(red: 0.037, green: 0.129, blue: 0.215),
                                  Color(red: 0.071, green: 0.227, blue: 0.344)]),
                startPoint: CGPoint(x: 0, y: size.height), endPoint: CGPoint(x: size.width, y: 0)))

            var earth = context
            earth.opacity = compact ? 0.70 : 1
            let disk = Path(ellipseIn: CGRect(x: center.x-radius, y: center.y-radius, width: radius*2, height: radius*2))
            let skyGlow = Gradient(stops: [.init(color: .clear, location: 0.60),
                                           .init(color: .cyan.opacity(0.13), location: 0.76),
                                           .init(color: .blue.opacity(0.075), location: 0.87),
                                           .init(color: .clear, location: 1)])
            earth.fill(whole, with: .radialGradient(skyGlow, center: center, startRadius: 0, endRadius: radius * 1.32))
            let light = CGPoint(x: center.x + radius * 0.58, y: center.y - radius * 0.85)
            earth.fill(disk, with: .radialGradient(Gradient(colors: [
                Color(red: 0.21, green: 0.48, blue: 0.68), Color(red: 0.07, green: 0.25, blue: 0.41),
                Color(red: 0.033, green: 0.12, blue: 0.23), Color(red: 0.018, green: 0.055, blue: 0.12)
            ]), center: light, startRadius: 0, endRadius: radius * 1.85))

            let longitude = -72.0 * .pi / 180 + seconds * 0.020
            let east = SIMD3(-sin(longitude), 0, cos(longitude))
            let north = SIMD3(-0.375 * cos(longitude), 0.927, -0.375 * sin(longitude))
            let front = SIMD3(0.927 * cos(longitude), 0.375, 0.927 * sin(longitude))
            func dot(_ a: SIMD3<Double>, _ b: SIMD3<Double>) -> Double { (a*b).sum() }
            func project(_ v: SIMD3<Double>) -> CGPoint {
                let x = dot(v, east), y = dot(v, north)
                return CGPoint(x: center.x + radius * (0.990*x + 0.139*y),
                               y: center.y + radius * (0.139*x - 0.990*y))
            }
            var dots = [Path](repeating: Path(), count: 4)
            for point in GlobeLand.points {
                let z = dot(point, front)
                guard z > 0.035 else { continue }
                let p = project(point)
                let intensity = 0.44 + 0.27 * dot(point, east) + 0.24 * dot(point, north) + 0.12 * z
                let band = min(3, max(0, Int(intensity * 4)))
                let r = radius * (0.0086 + 0.0033 * z)
                dots[band].addEllipse(in: CGRect(x: p.x-r, y: p.y-r, width: 2*r, height: 2*r))
            }
            let polarBlue = Color(red: 0.67, green: 0.90, blue: 1)
            for (index, path) in dots.enumerated() {
                earth.fill(path, with: .color(polarBlue.opacity(0.35 + 0.19 * Double(index))))
            }
            earth.stroke(disk, with: .linearGradient(Gradient(colors: [
                .white.opacity(0.84), .cyan.opacity(0.54), .clear, .white.opacity(0.1)
            ]), startPoint: light, endPoint: CGPoint(x: center.x-radius*0.6, y: center.y+radius*0.85)),
            lineWidth: max(0.65, radius * 0.014))

            for (index, samples) in Self.routes.enumerated() {
                let color = index == 0 ? Color(red: 0.70, green: 0.98, blue: 1)
                                       : Color(red: 0.88, green: 0.80, blue: 1)
                var line = Path()
                var connected = false
                for p in samples {
                    guard dot(p, front) > 0 else { connected = false; continue }
                    if connected { line.addLine(to: project(p)) } else { line.move(to: project(p)) }
                    connected = true
                }
                earth.stroke(line, with: .color(color.opacity(0.61)), lineWidth: max(0.55, radius * 0.009))
                let period = index == 0 ? 7.0 : 10.0
                let cycle = (seconds / period + (index == 0 ? 0.22 : 0.65)).truncatingRemainder(dividingBy: 1)
                let sample = samples[min(samples.count-1, Int(max(0,cycle)*Double(samples.count-1)))]
                if dot(sample, front) > 0 {
                    let spot = project(sample)
                    let glow = max(2.2, radius * 0.05)
                    earth.fill(Path(ellipseIn: CGRect(x: spot.x-glow, y: spot.y-glow, width: 2*glow, height: 2*glow)),
                               with: .radialGradient(Gradient(colors: [color, color.opacity(0.4), .clear]),
                                                     center: spot, startRadius: 0, endRadius: glow))
                    let pin = max(0.9, radius * 0.015)
                    earth.fill(Path(ellipseIn: CGRect(x: spot.x-pin, y: spot.y-pin, width: 2*pin, height: 2*pin)),
                               with: .color(.white))
                }
            }
            if let t = checkProgress, (0..<1).contains(t) {
                var sweep = earth
                sweep.clip(to: disk)
                let x = center.x-radius*1.6 + t*radius*3.2
                sweep.fill(disk, with: .linearGradient(Gradient(colors: [.clear, .cyan.opacity(0.22), .clear]),
                                                       startPoint: CGPoint(x: x-radius*0.25, y: center.y),
                                                       endPoint: CGPoint(x: x+radius*0.25, y: center.y-radius*0.12)))
            }
            // Keep long IPs and widget actions readable over the edge of the globe.
            if compact {
                context.fill(whole, with: .linearGradient(Gradient(colors: [
                    Color(red: 0.025, green: 0.068, blue: 0.12).opacity(0.75), .clear
                ]), startPoint: CGPoint(x: size.width*0.40, y: 0), endPoint: CGPoint(x: size.width, y: 0)))
            }
        }
        .saturation(monochrome ? 0 : 1)
        .accessibilityHidden(true)
        .allowsHitTesting(false)
    }

    /// Illustrative great-circle arcs above the surface, independent of the user's IP.
    private static let routes: [[SIMD3<Double>]] = {
        func vector(_ latitude: Double, _ longitude: Double) -> SIMD3<Double> {
            let lat = latitude * .pi / 180, lon = longitude * .pi / 180
            return SIMD3(cos(lat)*cos(lon), sin(lat), cos(lat)*sin(lon))
        }
        return [(vector(37.8,-122.4), vector(51.5,-0.1)), (vector(-23.5,-46.6), vector(38.7,-9.1))].map { a,b in
            let angle = acos(min(1, max(-1, (a*b).sum())))
            return (0...72).map { step in
                let f = Double(step)/72
                let point = (a * sin((1-f)*angle) + b * sin(f*angle)) / sin(angle)
                return point * (1 + 0.15 * sin(.pi*f))
            }
        }
    }()
}
