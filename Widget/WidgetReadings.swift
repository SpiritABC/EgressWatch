import Foundation

/// Every real snapshot/timeline probes the current route. An early manual reload
/// preserves the next hourly update, including when WidgetKit restarts the extension.
struct WidgetReadings {
    static let shared = WidgetReadings()
    let defaults: UserDefaults
    let fetch: () async -> Reading

    init(defaults: UserDefaults = .standard,
         fetch: @escaping () async -> Reading = { await EgressProbe().check(usingPrimary: false) }) {
        self.defaults = defaults
        self.fetch = fetch
    }

    func check() async -> Reading { await fetch() }

    func nextAutomaticDate(at now: Date) -> Date {
        let interval: TimeInterval = 3600
        let stored = defaults.object(forKey: "widgetNextAutomaticCheck") as? Date ?? now
        if stored > now && stored.timeIntervalSince(now) <= interval { return stored }
        let next: Date
        if stored <= now {
            let periods = floor(now.timeIntervalSince(stored) / interval) + 1
            next = stored.addingTimeInterval(periods * interval)
        } else {
            // The wall clock moved backwards.
            next = now.addingTimeInterval(interval)
        }
        defaults.set(next, forKey: "widgetNextAutomaticCheck")
        return next
    }
}
