import SwiftUI
import WidgetKit

struct StatusEntry: TimelineEntry {
    let date: Date
    let reading: Reading
    var expired = false
}

struct StatusProvider: TimelineProvider {
    func placeholder(in context: Context) -> StatusEntry {
        let now = Date()
        let details = IPPureDetails(city: "Portland", riskScore: 0, isResidential: true, isBroadcast: false, checkedAt: now)
        return StatusEntry(date: now, reading: Reading(state: .us, ip: "192.0.2.10", country: "US", source: "IPPure", date: now, details: details))
    }
    func getSnapshot(in context: Context, completion: @escaping (StatusEntry) -> Void) {
        if context.isPreview { completion(placeholder(in: context)); return }
        Task { completion(StatusEntry(date: .now, reading: await WidgetReadings.shared.update().reading)) }
    }
    func getTimeline(in context: Context, completion: @escaping (Timeline<StatusEntry>) -> Void) {
        Task {
            let update = await WidgetReadings.shared.update()
            let current = StatusEntry(date: .now, reading: update.reading)
            let expired = StatusEntry(date: update.expires, reading: update.reading, expired: true)
            completion(Timeline(entries: [current, expired], policy: .after(update.nextCheck)))
        }
    }
}

struct StatusView: View {
    @Environment(\.widgetFamily) private var family
    @Environment(\.showsWidgetContainerBackground) private var showsBackground
    @Environment(\.widgetRenderingMode) private var renderingMode
    let entry: StatusEntry

    var body: some View {
        StatusWidgetContent(entry: entry, compact: family == .systemSmall,
                            fullColor: showsBackground && renderingMode == .fullColor)
            .containerBackground(for: .widget) {
                GlobeArtwork(monochrome: renderingMode != .fullColor)
            }
            .widgetURL(URL(string: family == .systemSmall ? "egresswatch://refresh-widget" : "egresswatch://status"))
    }
}

struct StatusWidgetContent: View {
    let entry: StatusEntry
    let compact: Bool
    let fullColor: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        VStack(alignment: .leading, spacing: compact ? 2 : 4) {
            CardReadout(reading: entry.reading, compact: compact, expired: entry.expired, fullColor: fullColor)
                .invalidatableContent()
            Spacer(minLength: 0)
            HStack(spacing: compact ? 2 : 5) {
                Label(entry.reading.date.formatted(date: .omitted, time: .standard), systemImage: "clock")
                    .font(.system(size: compact ? 8.5 : 9.5, weight: .medium))
                    .monospacedDigit().lineLimit(1).minimumScaleFactor(0.78)
                    .contentTransition(.numericText())
                    .foregroundStyle(fullColor ? Color.white.opacity(0.82) : .secondary)
                    .accessibilityLabel("Last checked \(entry.reading.date.formatted(date: .omitted, time: .standard))")
                    .invalidatableContent()
                Spacer(minLength: 1)
                Link(destination: URL(string: "egresswatch://close-claude")!) {
                    CardActionLabel(quit: true, compact: compact, fullColor: fullColor)
                }
                .accessibilityLabel("Quit Claude")
                .help("Quit Claude")
                Link(destination: URL(string: "egresswatch://refresh-widget")!) {
                    CardActionLabel(quit: false, compact: compact, fullColor: fullColor)
                }
                .accessibilityLabel("Check IP now")
            }
        }
        .animation(reduceMotion ? nil : .easeInOut(duration: 0.35), value: entry.reading.date)
    }
}

@main struct StatusWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "EgressWatchStatus", provider: StatusProvider()) { entry in StatusView(entry: entry) }
            .configurationDisplayName("EgressWatch Exit IP")
            .description("See your last public IP and location check.")
            .supportedFamilies([.systemSmall, .systemMedium])
    }
}
