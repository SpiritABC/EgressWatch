import SwiftUI
import WidgetKit

struct StatusEntry: TimelineEntry {
    let date: Date
    let reading: Reading
    var expired = false
}

struct StatusProvider: TimelineProvider {
    func placeholder(in context: Context) -> StatusEntry {
        StatusEntry(date: .now, reading: Reading(state: .us, ip: "192.0.2.10", country: "US", source: "Cloudflare"))
    }
    func getSnapshot(in context: Context, completion: @escaping (StatusEntry) -> Void) {
        if context.isPreview { completion(placeholder(in: context)); return }
        Task { completion(StatusEntry(date: .now, reading: await WidgetReadings.shared.check())) }
    }
    func getTimeline(in context: Context, completion: @escaping (Timeline<StatusEntry>) -> Void) {
        Task {
            let reading = await WidgetReadings.shared.check()
            let next = WidgetReadings.shared.nextAutomaticDate(at: reading.date)
            let current = StatusEntry(date: reading.date, reading: reading)
            let expired = StatusEntry(date: reading.date.addingTimeInterval(75 * 60), reading: reading, expired: true)
            completion(Timeline(entries: [current, expired], policy: .after(next)))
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
        VStack(alignment: .leading, spacing: 3) {
            EgressSummary(reading: entry.reading, expired: entry.expired,
                          size: compact ? .small : .medium, fullColor: fullColor)
                .invalidatableContent()
            Spacer(minLength: 2)
            HStack(spacing: compact ? 3 : 7) {
                Label(entry.reading.date.formatted(date: .omitted, time: .standard), systemImage: "clock")
                    .font(.system(size: compact ? 9 : 10, weight: .medium))
                    .monospacedDigit()
                    .contentTransition(.numericText())
                    .foregroundStyle(fullColor ? Color.white.opacity(0.83) : .secondary)
                    .accessibilityLabel("Last checked \(entry.reading.date.formatted(date: .omitted, time: .standard))")
                    .invalidatableContent()
                Spacer(minLength: 1)
                if !compact {
                    Link(destination: URL(string: "egresswatch://close-claude")!) {
                        Text("Quit Claude…").font(.system(size: 11, weight: .medium))
                            .padding(.horizontal, 3).padding(.vertical, 5)
                    }
                    .foregroundStyle(fullColor ? Color.white : .primary)
                }
                Link(destination: URL(string: "egresswatch://refresh-widget")!) {
                    HStack(spacing: 4) {
                        Image(systemName: "arrow.clockwise")
                        if !compact { Text("Check now") }
                    }
                    .font(.system(size: 11, weight: .semibold))
                    .padding(.horizontal, compact ? 0 : 8)
                    .frame(minWidth: compact ? 28 : 0, minHeight: 26)
                    .background(fullColor ? Color(red: 0.10, green: 0.20, blue: 0.29) : Color.secondary.opacity(0.12), in: Capsule())
                    .contentShape(Rectangle())
                }
                .foregroundStyle(fullColor ? Color.white : .primary)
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
