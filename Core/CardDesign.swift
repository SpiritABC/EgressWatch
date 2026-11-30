import SwiftUI

struct CardReadout: View {
    let reading: Reading
    var compact = false
    var expired = false
    var fullColor = true

    private var ink: Color { fullColor ? .white : .primary }
    private var secondaryInk: Color { fullColor ? .white.opacity(0.81) : .secondary }

    var body: some View {
        VStack(alignment: .leading, spacing: compact ? 3 : 4) {
            HStack(spacing: 5) {
                Label(expired ? "Last known IP" : "Public IP", systemImage: "globe")
                    .font(.system(size: compact ? 9 : 10, weight: .semibold))
                    .foregroundStyle(secondaryInk)
                if compact {
                    Spacer(minLength: 2)
                    if !reading.country.isEmpty && !expired {
                        Text(verbatim: reading.country)
                            .font(.system(size: 9, weight: .bold)).foregroundStyle(ink)
                            .padding(.horizontal, 5).padding(.vertical, 1)
                            .background(ink.opacity(0.13), in: Capsule())
                            .accessibilityLabel(reading.regionName)
                    }
                } else {
                    ExitLocation(reading: reading, expired: expired, compact: true, fullColor: fullColor)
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
        .background(fullColor ? (quit ? Color(red: 0.23, green: 0.18, blue: 0.24)
                                      : Color(red: 0.09, green: 0.23, blue: 0.32))
                              : Color.secondary.opacity(0.13), in: Capsule())
        .overlay { Capsule().strokeBorder((fullColor ? Color.white : .primary).opacity(0.22), lineWidth: 0.7) }
        .contentShape(Capsule())
        .fixedSize()
    }
}
