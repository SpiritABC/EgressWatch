import Foundation

/// WidgetKit asks for snapshots and timelines independently for each placement.
/// Use the host's most recent observation, or coalesce a standalone probe when it expires.
actor WidgetReadings {
    struct Update {
        let reading: Reading
        let nextCheck: Date
        let expires: Date

        func reading(at date: Date) -> Reading {
            var value = reading
            if (value.clashValidUntil ?? .distantPast) <= date {
                value.clash = nil
                value.clashValidUntil = nil
            }
            return value
        }
    }

    typealias Fetch = (Bool, (Date?) async -> Void) async -> Reading
    static let shared = WidgetReadings()
    private let schedule: PollSchedule
    private let detailsCache: IPPureDetailsCache
    private let loadFeed: () -> WidgetFeed?
    private let fetch: Fetch
    private var inFlight: Task<Reading, Never>?

    init(defaults: UserDefaults = .standard, loadFeed: @escaping () -> WidgetFeed? = WidgetFeed.load,
         fetch: @escaping Fetch = { primary, onLimit in
             await EgressProbe().check(usingPrimary: primary, onRateLimit: onLimit)
         }) {
        schedule = PollSchedule(defaults: defaults)
        detailsCache = IPPureDetailsCache(defaults: defaults)
        self.loadFeed = loadFeed
        self.fetch = fetch
    }

    func update(at now: Date = .now) async -> Update {
        let feed = loadFeed()
        if let feed {
            if schedule.minutes != feed.minutes { schedule.minutes = feed.minutes }
            if let end = feed.retryAfter, end > now, end > (schedule.retryAfter ?? .distantPast) {
                schedule.rateLimited(until: end, at: now)
            }
        }
        let interval = TimeInterval(schedule.minutes * 60)
        let grace = min(30, interval / 10)
        let anchor = nextRegularDate(at: now, interval: interval)
        let shared = feed?.reading
        if let shared, isFresh(shared, at: now, for: interval + grace) {
            return update(for: shared, host: shared, next: anchor, interval: interval, grace: grace, shared: true)
        }
        let previousLocal = schedule.defaults.data(forKey: "standaloneWidgetReading").flatMap {
            try? JSONDecoder().decode(Reading.self, from: $0)
        }
        if let local = previousLocal, isFresh(local, at: now, for: interval) {
            return update(for: local, host: shared, next: anchor, interval: interval, grace: grace, shared: false)
        }
        let newestHost = shared.flatMap { $0.date > (previousLocal?.date ?? .distantPast) ? $0 : nil }
        let local = await standalone(at: now, previousHost: newestHost)
        // A manual host check may have completed while the standalone query was in flight.
        let latest = loadFeed()?.reading
        if let latest, latest.date != shared?.date,
           isFresh(latest, at: max(now, latest.date), for: interval + grace) {
            return update(for: latest, host: latest, next: anchor, interval: interval, grace: grace, shared: true)
        }
        return update(for: local, host: latest, next: anchor, interval: interval, grace: grace, shared: false)
    }

    private func isFresh(_ reading: Reading, at now: Date, for duration: TimeInterval) -> Bool {
        (0..<duration).contains(now.timeIntervalSince(reading.date))
    }

    private func update(for reading: Reading, host: Reading?, next: Date, interval: TimeInterval,
                        grace: TimeInterval, shared: Bool) -> Update {
        let due = reading.date.addingTimeInterval(interval)
        let expires = due.addingTimeInterval(grace)
        // Only the unsandboxed monitor observes Clash. An independent IP sample can
        // still carry a fresh host observation, even when their poll times differ.
        var value = reading
        value.clash = host?.clash
        value.clashValidUntil = host?.clashValidUntil
        return Update(reading: value, nextCheck: min(next, shared ? expires : due), expires: expires)
    }

    private func nextRegularDate(at now: Date, interval: TimeInterval) -> Date {
        let key = "widgetAutomaticAnchor"
        guard let anchor = schedule.defaults.object(forKey: key) as? Date, anchor <= now else {
            schedule.defaults.set(now, forKey: key)
            return now.addingTimeInterval(interval)
        }
        let periods = floor(now.timeIntervalSince(anchor) / interval) + 1
        return anchor.addingTimeInterval(periods * interval)
    }

    private func standalone(at now: Date, previousHost: Reading?) async -> Reading {
        if let inFlight { return await inFlight.value }
        let usePrimary = schedule.reservePrimary(at: now)
        let task = Task {
            let sample = await fetch(usePrimary) { end in self.schedule.rateLimited(until: end, at: now) }
            if let previousHost, let details = previousHost.details,
               (0..<IPPureDetailsCache.lifetime).contains(now.timeIntervalSince(details.checkedAt)),
               sample.source != "IPPure" {
                // A saved host profile can fill a standalone fallback only for the same IP and country.
                detailsCache.remember(previousHost)
            }
            let reading = detailsCache.applying(to: sample, at: max(now, sample.date))
            if let data = try? JSONEncoder().encode(reading) {
                schedule.defaults.set(data, forKey: "standaloneWidgetReading")
            }
            return reading
        }
        inFlight = task
        let result = await task.value
        inFlight = nil
        return result
    }
}
