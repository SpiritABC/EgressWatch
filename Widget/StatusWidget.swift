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
    @Environment(\.widgetFamily) var family
    let entry: StatusEntry
    var body: some View {
        let value = entry.reading
        let state = entry.expired ? ExitState.unknown : value.state
        VStack(alignment: .leading, spacing: 5) {
            HStack {
                Label("Exit IP", systemImage: "network").font(.caption.bold())
                Spacer()
                Image(systemName: state.symbol)
                    .foregroundStyle(state == .us ? Color.green : state.unsafe ? .orange : .secondary)
            }
            Spacer(minLength: 3)
            Text(entry.expired ? "Awaiting update" : state.title).font(.title3.bold())
            if !value.ip.isEmpty {
                Text(value.ip).font(.system(.caption, design: .monospaced))
                    .lineLimit(2).minimumScaleFactor(0.75).privacySensitive()
            }
            HStack {
                Text("Checked \(value.date.formatted(date: .omitted, time: .shortened))")
                    .font(.caption2).foregroundStyle(.secondary)
                if family == .systemMedium {
                    Spacer()
                    Link(destination: URL(string: "egresswatch://close-claude")!) {
                        Label("Quit Claude…", systemImage: "power").font(.caption.bold())
                    }
                }
            }
        }
        .containerBackground(.fill.tertiary, for: .widget)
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
