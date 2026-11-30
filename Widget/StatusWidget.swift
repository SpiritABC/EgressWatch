import SwiftUI
import WidgetKit

struct StatusEntry: TimelineEntry {
    let date: Date
    let reading: Reading
    var expired = false
}

struct StatusProvider: TimelineProvider {
    func placeholder(in context: Context) -> StatusEntry {
        StatusEntry(date: .now, reading: Reading(state: .us, ip: "192.0.2.10", country: "US", source: "IPPure"))
    }
    func getSnapshot(in context: Context, completion: @escaping (StatusEntry) -> Void) {
        if context.isPreview { completion(placeholder(in: context)); return }
        Task { completion(StatusEntry(date: .now, reading: await EgressProbe().check())) }
    }
    func getTimeline(in context: Context, completion: @escaping (Timeline<StatusEntry>) -> Void) {
        Task {
            let reading = await EgressProbe().check()
            let current = StatusEntry(date: reading.date, reading: reading)
            let expired = StatusEntry(date: reading.date.addingTimeInterval(20 * 60), reading: reading, expired: true)
            completion(Timeline(entries: [current, expired], policy: .after(reading.date.addingTimeInterval(15 * 60))))
        }
    }
}

struct StatusView: View {
    @Environment(\.widgetFamily) private var family
    @Environment(\.showsWidgetContainerBackground) private var showsBackground
    @Environment(\.widgetRenderingMode) private var renderingMode
    let entry: StatusEntry

    var body: some View {
        let compact = family == .systemSmall
        let fullColor = showsBackground && renderingMode == .fullColor
        let state = entry.expired ? ExitState.unknown : entry.reading.state
        VStack(alignment: .leading, spacing: 3) {
            EgressSummary(reading: entry.reading, expired: entry.expired, compact: compact, fullColor: fullColor)
            Spacer(minLength: 2)
            HStack(alignment: .lastTextBaseline) {
                Label(entry.reading.date.formatted(date: .omitted, time: .shortened), systemImage: "clock")
                    .font(.system(size: compact ? 9 : 11, weight: .medium))
                    .monospacedDigit()
                    .foregroundStyle(fullColor ? Color.white.opacity(0.8) : .secondary)
                    .accessibilityLabel("Last checked \(entry.reading.date.formatted(date: .omitted, time: .shortened))")
                if !compact {
                    Spacer()
                    Link(destination: URL(string: "egresswatch://close-claude")!) {
                        Label("Quit Claude…", systemImage: "power")
                            .font(.system(size: 11, weight: .medium))
                            .padding(.horizontal, 9).padding(.vertical, 4)
                            .background(.primary.opacity(0.08), in: Capsule())
                    }
                    .foregroundStyle(fullColor ? Color.white : .primary)
                }
            }
        }
        .containerBackground(for: .widget) { EgressBackdrop(state: state) }
        .widgetURL(URL(string: "egresswatch://status"))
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
