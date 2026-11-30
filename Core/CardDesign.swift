import SwiftUI

extension ClashStatus.State {
    var shortLabel: String {
        switch self {
        case .healthy: return "TUN on"
        case .tunOff: return "TUN off"
        case .notRunning: return "Clash stopped"
        case .unavailable: return "TUN unverified"
        }
    }

    var spokenStatus: String {
        switch self {
        case .healthy: return "Clash Verge running, TUN on"
        case .tunOff: return "Clash Verge running, TUN off"
        case .notRunning: return "Clash Verge not running"
        case .unavailable: return "Clash Verge status unverified"
        }
    }
}

extension Reading {
    var routeInterrupted: Bool { state.unsafe || clash?.requiresClaudeQuit == true }
}

struct ClashBadge: View {
    let status: ClashStatus?
    var size: EgressPanelSize = .dashboard
    var fullColor = true

    private var tint: Color {
        guard fullColor else { return .primary }
        switch status?.state {
        case .healthy: return Color(red: 0.73, green: 0.90, blue: 1)
        case .tunOff, .notRunning: return Color(red: 1, green: 0.81, blue: 0.64)
        case .unavailable, nil: return .white.opacity(0.82)
        }
    }

    private var title: String {
        let name = size == .dashboard ? "Clash Verge" : "Clash"
        guard let state = status?.state else { return name + " pending" }
        if size == .small { return state.shortLabel }
        if state == .notRunning { return name + " stopped" }
        return name + " · " + state.shortLabel
    }

    private var symbol: String {
        switch status?.state {
        case .healthy: return "arrow.triangle.branch"
        case .tunOff, .notRunning: return "exclamationmark.triangle.fill"
        case .unavailable, nil: return "questionmark.circle"
        }
    }

    private var helpText: String {
        guard let status else { return "Clash Verge has not been checked" }
        let date: Date.FormatStyle.DateStyle = Calendar.current.isDateInToday(status.checkedAt) ? .omitted : .abbreviated
        return status.state.spokenStatus + ". Checked " + status.checkedAt.formatted(date: date, time: .standard)
    }

    var body: some View {
        HStack(spacing: 3) {
            Image(systemName: symbol).imageScale(.small)
            Text(verbatim: title).lineLimit(1).minimumScaleFactor(0.86)
        }
        .font(.system(size: size == .dashboard ? 11 : 9.5, weight: .semibold))
        .padding(.horizontal, size == .dashboard ? 8 : 5)
        .padding(.vertical, size == .small ? 1 : 3)
        .foregroundStyle(tint)
        .background {
            Capsule().fill(fullColor ? Color(red: 0.055, green: 0.105, blue: 0.15).opacity(0.94) : .clear)
            Capsule().fill(tint.opacity(0.12))
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(helpText)
        .help(helpText)
    }
}

struct CardReadout: View {
    let reading: Reading
    var compact = false
    var expired = false
    var fullColor = true

    private var ink: Color { fullColor ? .white : .primary }
    private var secondaryInk: Color { fullColor ? .white.opacity(0.81) : .secondary }

    var body: some View {
        VStack(alignment: .leading, spacing: compact ? 3 : 4) {
            HStack(spacing: compact ? 2 : 5) {
                if compact {
                    ClashBadge(status: reading.clash, size: .small, fullColor: fullColor)
                    Spacer(minLength: 2)
                    if !reading.country.isEmpty && !expired {
                        Text(verbatim: reading.country)
                            .font(.system(size: 9, weight: .bold)).foregroundStyle(ink)
                            .padding(.horizontal, 5).padding(.vertical, 1)
                            .background(ink.opacity(0.13), in: Capsule())
                            .accessibilityLabel(reading.regionName)
                    } else if expired {
                        Image(systemName: "clock").foregroundStyle(secondaryInk)
                            .accessibilityLabel("Last known IP")
                    }
                } else {
                    Label(expired ? "Last known IP" : "Public IP", systemImage: "globe")
                        .font(.system(size: 10, weight: .semibold)).foregroundStyle(secondaryInk)
                        .fixedSize()
                    ExitLocation(reading: reading, expired: expired, compact: true, fullColor: fullColor)
                    ClashBadge(status: reading.clash, size: .medium, fullColor: fullColor)
                        .layoutPriority(1)
                }
            }
            PublicIPAddress(reading: reading, size: compact ? .small : .medium, fullColor: fullColor)
                .contentTransition(.numericText())
            if compact {
                VStack(alignment: .leading, spacing: 2) {
                    compactItem("network", label: "Network type", value: reading.details?.networkType)
                    compactItem("mappin", label: "City", value: reading.details?.city)
                    compactItem("gauge.with.dots.needle.50percent", label: "Risk score",
                                value: "Risk " + (reading.details?.riskScore.map(String.init) ?? "—"))
                }
            } else {
                HStack(spacing: 0) {
                    metric(cached ? "Type · cached" : "Type", value: reading.details?.networkType)
                    separator
                    metric("City", value: reading.details?.city)
                    separator
                    metric("Risk score", value: reading.details?.riskScore.map(String.init))
                        .frame(maxWidth: 65)
                }
                .padding(.horizontal, 8).padding(.vertical, 4)
                .background((fullColor ? Color.black : Color.secondary).opacity(fullColor ? 0.22 : 0.08),
                            in: RoundedRectangle(cornerRadius: 6))
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var cached: Bool { reading.details != nil && reading.source != "IPPure" }
    private var separator: some View {
        Rectangle().fill(secondaryInk.opacity(0.22)).frame(width: 1, height: 17).padding(.horizontal, 8)
    }
    private func metric(_ label: String, value: String?) -> some View {
        VStack(alignment: .leading, spacing: 1) {
            Text(label).font(.system(size: 9, weight: .medium)).foregroundStyle(secondaryInk)
            Text(verbatim: value ?? "—").font(.system(size: 12, weight: .semibold))
                .foregroundStyle(ink).lineLimit(1).minimumScaleFactor(0.84)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(label): \(value ?? "Unavailable")")
        .privacySensitive()
    }
    private func compactItem(_ symbol: String, label: String, value: String?) -> some View {
        HStack(spacing: 4) {
            Image(systemName: symbol).font(.system(size: 9)).frame(width: 12).foregroundStyle(secondaryInk)
            Text(verbatim: value ?? "—").font(.system(size: 10, weight: .medium))
                .foregroundStyle(ink).lineLimit(1).truncationMode(.tail)
            if cached && label == "Network type" {
                Image(systemName: "clock.arrow.circlepath").font(.system(size: 8)).foregroundStyle(secondaryInk)
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(label): \(value ?? "Unavailable")")
        .privacySensitive()
    }
}

struct CardActionLabel: View {
    let quit: Bool
    var compact = false
    var busy = false
    var fullColor = true

    var body: some View {
        HStack(spacing: 4) {
            Image(systemName: quit ? "power" : busy ? "hourglass" : "arrow.clockwise")
            if !compact { Text(quit ? "Quit Claude" : busy ? "Checking…" : "Check now") }
        }
        .font(.system(size: 10.5, weight: .semibold))
        .lineLimit(1)
        .padding(.horizontal, compact ? 0 : 8)
        .frame(minWidth: compact ? 27 : nil, minHeight: compact ? 22 : 25)
        .foregroundStyle(fullColor ? Color.white : .primary)
        .background(fullColor ? (quit ? Color(red: 0.26, green: 0.19, blue: 0.26)
                                      : Color(red: 0.10, green: 0.25, blue: 0.35))
                              : Color.secondary.opacity(0.17))
        .clipShape(Capsule(style: .circular))
        .contentShape(Capsule(style: .circular))
        .fixedSize()
    }
}
