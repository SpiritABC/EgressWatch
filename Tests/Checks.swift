import Foundation

@main struct Checks {
    static func expect(_ condition: Bool, _ message: String) {
        if !condition { fatalError(message) }
    }

    static func incidentChecks() {
        var incident = Incident()
        func observe(_ state: ExitState, _ start: Double, _ end: Double, _ automatic: Bool = true) -> Incident.Action {
            incident.observe(state, started: start, now: end, automatic: automatic)
        }
        expect(observe(.foreign, 0, 0) == .alertAndReconnect, "foreign exit must alert")
        let first = incident.generation
        expect(observe(.foreign, 11, 11) == .none && incident.phase == .reconnecting, "wait for Wi-Fi attempt")
        incident.wifiFinished(generation: first)
        expect(observe(.foreign, 12, 13) == .none && incident.phase == .grace(23), "ten seconds start after failed verification")
        expect(observe(.foreign, 22, 25) == .none, "old probe cannot authorize termination")
        expect(observe(.foreign, 26, 27) == .stopClaude, "fresh post-deadline failure")
        expect(observe(.offline, 45, 45) == .none, "one automatic action per incident")
        _ = observe(.us, 46, 46)
        expect(observe(.offline, 50, 50) == .alertAndReconnect, "separate offline incident")
        incident.wifiFinished(generation: first)
        expect(incident.phase == .reconnecting, "stale Wi-Fi completion ignored")
        incident.wifiFinished(generation: incident.generation)
        _ = observe(.offline, 51, 51)
        expect(observe(.us, 61, 61) == .none && incident.phase == .idle, "recovery cancels stop")
        for state in [ExitState.offline, .foreign] {
            _ = observe(state, 70, 70)
            incident.wifiFinished(generation: incident.generation)
            expect(observe(state, 71, 71, false) == .none && incident.phase == .handled, "auto off")
            _ = observe(.us, 72, 72)
            _ = observe(state, 74, 74)
            incident.wifiFinished(generation: incident.generation)
            _ = observe(state, 75, 75)
            incident.cancelAutomatic()
            expect(observe(state, 90, 90, false) == .none && incident.phase == .handled, "toggle off mid-countdown")
            _ = observe(.us, 91, 91)
        }
        _ = observe(.foreign, 100, 101)
        incident.wifiFinished(generation: incident.generation)
        _ = observe(.foreign, 102, 103)
        expect(observe(.unknown, 114, 114) == .none && incident.phase == .idle, "ambiguous final reading cancels stop")
    }

    static func pollingChecks() async {
        let suite = "EgressWatch.checks." + UUID().uuidString
        let defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite) }
        let policy = PollSchedule(defaults: defaults)
        let t = Date(timeIntervalSince1970: 1_800_000_000)
        expect(policy.minutes == 60 && policy.reservePrimary(at: t), "initial hourly IPPure reservation")
        let tap = t.addingTimeInterval(3)
        expect(!policy.usesPrimary(for: .scheduled, routine: true, at: tap), "path-triggered automatic check respects quota")
        for kind in [PollRequests.Kind.manual, .widget] {
            expect(policy.usesPrimary(for: kind, routine: false, at: tap), "explicit checks use IPPure, even during an incident")
        }
        expect(policy.routineDelay(after: t, at: t, networkAvailable: true) == 3600, "healthy hourly cadence")
        expect(policy.routineDelay(after: t.addingTimeInterval(60), at: t.addingTimeInterval(60), networkAvailable: true) == 3540, "extra checks preserve original primary deadline")
        expect(!policy.usesPrimary(for: .scheduled, routine: false, at: t.addingTimeInterval(3600)), "incident verification never consumes primary reservation")
        policy.minutes = 120
        expect(!policy.reservePrimary(at: t.addingTimeInterval(3600)), "longer interval moves the deadline")
        policy.minutes = 0
        expect(policy.minutes == 1 && policy.reservePrimary(at: t.addingTimeInterval(60)), "shorter interval and lower bound")
        let blockedUntil = t.addingTimeInterval(10_000)
        policy.rateLimited(until: blockedUntil, at: t)
        let restarted = PollSchedule(defaults: UserDefaults(suiteName: suite)!)
        for kind in [PollRequests.Kind.manual, .widget, .scheduled] {
            expect(!restarted.usesPrimary(for: kind, routine: true, at: blockedUntil.addingTimeInterval(-1)), "persisted 429 also applies to explicit checks")
        }
        expect(restarted.routineDelay(after: t, at: t, networkAvailable: true) == 60, "fallback uses configured interval during cooldown")
        expect(restarted.usesPrimary(for: .widget, routine: true, at: blockedUntil) && restarted.reservePrimary(at: blockedUntil), "429 expires; manual request does not consume a due schedule")
        restarted.rateLimited(until: nil, at: blockedUntil)
        expect(!restarted.reservePrimary(at: blockedUntil.addingTimeInterval(3599)), "missing Retry-After backs off an hour")
        restarted.minutes = 50_000
        expect(restarted.minutes == 1440, "interval upper bound")
        let retry = EgressProbe.retryDate("120", at: t)
        expect(retry == t.addingTimeInterval(120), "delta-seconds Retry-After")
        expect(EgressProbe.retryDate("Wed, 21 Oct 2015 07:28:00 GMT", at: t) == Date(timeIntervalSince1970: 1445412480), "HTTP-date Retry-After")
        expect(EgressProbe.retryDate("invalid", at: t) == nil, "malformed retry header")
        var requests = PollRequests()
        requests.finish(.scheduled, routine: true, at: t)
        requests.enqueue(widget: false)
        requests.enqueue(widget: true)
        expect(requests.take(scheduledDue: true) == .manual && requests.take(scheduledDue: true) == .widget, "queued clicks survive in-flight automatic checks")
        requests.finish(.manual, routine: true, at: t.addingTimeInterval(10))
        requests.finish(.widget, routine: true, at: t.addingTimeInterval(20))
        expect(requests.lastRoutine == t && requests.take(scheduledDue: true) == .scheduled, "manual checks preserve the routine deadline")
        requests.retry(.widget)
        expect(requests.take(scheduledDue: false) == .widget, "manual check retries after a path change")
        let alternate = EgressProbe { url in
            expect(url == EgressProbe.backup, "alternate-only verification must skip IPPure")
            return .http(200, Data("ip=192.0.2.1\nloc=US\n".utf8))
        }
        expect(await alternate.check(usingPrimary: false).source == "Cloudflare", "alternate-only reading")
        let limited = EgressProbe { url in
            if url == EgressProbe.primary { return .http(429, Data(), retryAfter: "120") }
            return .http(200, Data("ip=192.0.2.1\nloc=US\n".utf8))
        }
        var received: Date?
        let checked = await limited.check(usingPrimary: true) { received = $0 }
        expect(checked.state == .us && (received?.timeIntervalSinceNow ?? 0) > 118, "forward 429 deadline even when backup succeeds")
    }

    static func detailChecks() async throws {
        func primary(_ json: String) async -> Reading {
            await EgressProbe { url in
                expect(url == EgressProbe.primary, "optional IPPure fields must not trigger fallback")
                return .http(200, Data(json.utf8))
            }.check(usingPrimary: true)
        }

        let full = await primary(#"{"ip":"192.0.2.1","countryCode":"us","city":" Portland ","fraudScore":0,"isResidential":false,"isBroadcast":true}"#)
        expect(full.state == .us && full.details == IPPureDetails(city: "Portland", riskScore: 0, isResidential: false, isBroadcast: true, checkedAt: full.date), "preserve reported values including false/zero and profile date")
        expect(full.details?.networkType == "Non-residential", "non-residential does not invent a datacenter classification")
        expect(try JSONDecoder().decode(Reading.self, from: JSONEncoder().encode(full)) == full, "widget transfer preserves provider details")
        let unknown = await primary(#"{"ip":"192.0.2.1","countryCode":"US","city":"  ","isBroadcast":null,"isResidential":"false","fraudScore":-1}"#)
        expect(unknown.state == .us && unknown.details == nil, "missing, malformed and negative scores remain unknown; location still usable")
        let partial = await primary(#"{"ip":"192.0.2.1","countryCode":"CA","isResidential":true,"isBroadcast":false,"fraudScore":"?"}"#)
        expect(partial.state == .foreign && partial.details?.networkType == "Residential" && partial.details?.isBroadcast == false && partial.details?.riskScore == nil, "decode each optional trait independently")
        let broadcastOnly = await primary(#"{"ip":"192.0.2.1","countryCode":"US","isBroadcast":false}"#)
        expect(broadcastOnly.details?.networkType == nil, "broadcast status does not imply a network type")
        let hosting = await primary(#"{"ip":"192.0.2.1","countryCode":"US","isResidential":false,"isDataCenter":true}"#)
        expect(hosting.details?.networkType == "Data center", "use a datacenter classification only when explicit")

        let suite = "EgressWatch.detailTests." + UUID().uuidString
        let defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite) }
        let cache = IPPureDetailsCache(defaults: defaults)
        let ipv6 = await primary(#"{"ip":"2001:db8::a","countryCode":"US","city":"Portland","fraudScore":0}"#)
        expect(ipv6.details?.riskScore == nil && ipv6.details?.city == "Portland", "IPPure does not score IPv6")
        let later = ipv6.date.addingTimeInterval(120)
        let alternate = Reading(state: .us, ip: "2001:0DB8:0000:0000:0000:0000:0000:000A", country: "US", source: "Cloudflare", date: later)
        _ = cache.applying(to: ipv6, at: ipv6.date)
        let restarted = IPPureDetailsCache(defaults: UserDefaults(suiteName: suite)!)
        let recent = restarted.applying(to: alternate, at: later)
        expect(recent.source == "Cloudflare" && recent.date == later && recent.details == ipv6.details, "same normalized IP and country reuse separate timestamped profile across restart")
        expect(restarted.applying(to: Reading(state: .offline), at: later).details == nil, "offline carries no details")
        var changed = alternate
        changed.country = "CA"
        expect(cache.applying(to: changed, at: later).details == nil && cache.applying(to: alternate, at: later).details == nil, "country disagreement invalidates cache")
        _ = cache.applying(to: ipv6, at: ipv6.date)
        changed = alternate
        changed.ip = "2001:db8::b"
        expect(cache.applying(to: changed, at: later).details == nil, "changed IP must not inherit metadata")
        _ = cache.applying(to: ipv6, at: ipv6.date)
        expect(cache.applying(to: alternate, at: ipv6.date.addingTimeInterval(IPPureDetailsCache.lifetime)).details == nil, "expire old provider profile")
        _ = cache.applying(to: ipv6, at: ipv6.date)
        var empty = ipv6
        empty.details = nil
        _ = cache.applying(to: empty, at: later)
        expect(cache.applying(to: alternate, at: later).details == nil, "a successful empty profile replaces prior attributes")
    }

    static func widgetChecks() async throws {
        final class Fixture {
            let start = Date(timeIntervalSince1970: 1_800_000_000)
            var feed: WidgetFeed?
            var now: Date
            var providers: [Bool] = []
            var rateLimit: Date?
            init() { now = start }
            func fetch(_ primary: Bool, onLimit: (Date?) async -> Void) async -> Reading {
                providers.append(primary)
                if let rateLimit { await onLimit(rateLimit) }
                await Task.yield()
                return Reading(state: .us, ip: "192.0.2.1", country: "US",
                               source: primary && rateLimit == nil ? "IPPure" : "Cloudflare", date: now)
            }
        }
        let suite = "EgressWatch.widgetTests." + UUID().uuidString
        let defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite) }
        let fixture = Fixture()
        let t = fixture.start
        func instance() -> WidgetReadings {
            WidgetReadings(defaults: defaults, loadFeed: { fixture.feed }, fetch: fixture.fetch)
        }
        let widget = instance()
        let details = IPPureDetails(city: "Seattle", riskScore: 0, isResidential: true, isBroadcast: false, checkedAt: t)
        let initial = Reading(state: .us, ip: "192.0.2.1", country: "US", source: "IPPure", date: t, details: details)
        fixture.feed = WidgetFeed(reading: initial, minutes: 60)
        let first = await widget.update(at: t)
        expect(first.reading == initial && fixture.providers.isEmpty, "widget uses published IPPure profile without second query")
        var withClash = initial
        withClash.clash = ClashStatus(state: .healthy, checkedAt: t)
        withClash.clashValidUntil = t.addingTimeInterval(66)
        fixture.feed = WidgetFeed(reading: withClash, minutes: 60)
        let guarded = await widget.update(at: t)
        expect(guarded.reading(at: t).clash?.state == .healthy &&
               guarded.reading(at: t.addingTimeInterval(66)).clash == nil &&
               guarded.reading(at: t.addingTimeInterval(66)).ip == initial.ip,
               "widget Clash ages independently of IP without making a second request")
        let manualTime = t.addingTimeInterval(300)
        let manual = Reading(state: .offline, source: "No network connection", date: manualTime)
        fixture.feed = WidgetFeed(reading: manual, minutes: 60)
        let next = await widget.update(at: manualTime)
        expect(next.reading == manual && next.nextCheck == first.nextCheck && fixture.providers.isEmpty, "host manual update immediately replaces result and preserves timer")
        fixture.feed = WidgetFeed(reading: manual, minutes: 1)
        let near = await widget.update(at: manualTime.addingTimeInterval(60))
        expect(near.nextCheck == manualTime.addingTimeInterval(66) && fixture.providers.isEmpty, "short host grace never pushes a stale fallback out another interval")
        fixture.now = near.nextCheck
        async let a = widget.update(at: near.nextCheck)
        async let b = widget.update(at: near.nextCheck)
        let both = await (a, b)
        expect(fixture.providers == [true] && both.0.reading == both.1.reading, "stale host falls back to one IPPure request across widget families")
        let reopened = instance()
        expect(await reopened.update(at: fixture.now.addingTimeInterval(10)).reading == both.0.reading && fixture.providers == [true], "persist standalone reading across extension relaunch")
        let unknown = Reading(state: .unknown, source: "Location unavailable", date: fixture.now.addingTimeInterval(10))
        fixture.feed = WidgetFeed(reading: unknown, minutes: 120)
        let latest = await widget.update(at: unknown.date)
        expect(latest.reading == unknown && latest.nextCheck == t.addingTimeInterval(7200), "latest host unknown is authoritative; increased interval takes effect")
        fixture.feed = nil
        fixture.now = t.addingTimeInterval(8000)
        fixture.rateLimit = fixture.now.addingTimeInterval(12_000)
        _ = await widget.update(at: fixture.now)
        expect(fixture.providers == [true, true], "without a host feed standalone queries IPPure after its normal interval")
        fixture.now = fixture.now.addingTimeInterval(7201)
        fixture.rateLimit = nil
        _ = await instance().update(at: fixture.now)
        expect(fixture.providers == [true, true, false], "standalone 429 survives extension relaunch")
        fixture.now = fixture.now.addingTimeInterval(7201)
        fixture.feed = WidgetFeed(reading: initial, minutes: 1, retryAfter: fixture.now.addingTimeInterval(3600))
        let limited = await widget.update(at: fixture.now)
        expect(fixture.providers.last == false && limited.reading.source == "Cloudflare", "standalone honors an unexpired host rate limit")
    }

    static func main() async throws {
        try await ClashChecks.run()
        try await clashMonitorChecks()
        try await dashboardWindowChecks()
        incidentChecks()
        await pollingChecks()
        try await detailChecks()
        try await widgetChecks()
        expect(ReleaseVersion("v1.10.0")! > ReleaseVersion("1.9.9")!, "compare release numbers numerically")
        expect(ReleaseVersion("0.2") == ReleaseVersion("v0.2.0"), "version aliases compare equally")
        for invalid in ["1..3", "v1.2.0-beta", "1.2.0/asset", "0.2.x"] {
            expect(ReleaseVersion(invalid) == nil, "reject invalid release tag")
        }
        let release = PublicRelease(tag_name: "v0.3.0", draft: false, prerelease: false,
                                    assets: [.init(name: "EgressWatch-arm64.zip", state: "uploaded")]).release
        expect(release?.download?.absoluteString == "https://github.com/SpiritABC/EgressWatch/releases/download/v0.3.0/EgressWatch-arm64.zip", "official arm64 release URL")
        let missing = PublicRelease(tag_name: "v0.3.0", draft: false, prerelease: false, assets: []).release
        expect(missing?.download == nil && missing?.page.lastPathComponent == "v0.3.0", "missing asset falls back to release page")
        expect(PublicRelease(tag_name: "v0.3.0", draft: false, prerelease: true, assets: []).release == nil, "stable releases only")
        let preferred = "Preferred networks on en0:\n\t Studio \n\tCafé\n\t Studio \n"
        let listed = WiFi.savedNetworks(from: .init(ok: true, output: preferred)) {
            fatalError("Complete networksetup list should not request CoreWLAN profiles")
        }
        expect(listed.names == [" Studio ", "Café"] && listed.message.isEmpty, "exact SSIDs, order and duplicates")
        let hidden = "Preferred networks on en0:\n\tLibrary\n\t<redacted>\n"
        let recovered = WiFi.savedNetworks(from: .init(ok: true, output: hidden)) { ["Library", "<private>", "Café"] }
        expect(recovered.names == ["Library", "Café"], "privacy placeholders and CoreWLAN fallback")
        let unavailable = WiFi.savedNetworks(from: .init(ok: false, output: "unavailable")) { [] }
        expect(unavailable.names.isEmpty && !unavailable.message.isEmpty, "unavailable saved Wi-Fi")
        let empty = WiFi.savedNetworks(from: .init(ok: true, output: "en0 has no preferred networks.")) { [] }
        expect(empty.names.isEmpty && empty.message == "No saved Wi-Fi networks found.", "empty saved Wi-Fi")
        func sample(_ first: ProbeReply, _ second: ProbeReply = .unavailable, _ control: ProbeReply = .unavailable) async -> Reading {
            await EgressProbe { url in
                if url == EgressProbe.primary { return first }
                if url == EgressProbe.backup { return second }
                return control
            }.check(usingPrimary: true)
        }
        let us = await sample(.http(200, Data(#"{"ip":"192.0.2.1","countryCode":"US","asn":123}"#.utf8)))
        expect(us.state == .us && us.source == "IPPure", "primary IPv4")
        let other = await sample(.http(429, Data()), .http(200, Data("ip=2001:db8::6\nloc=CA\n".utf8)))
        expect(other.state == .foreign && other.country == "CA", "rate limit fallback and IPv6")
        for payload in ["{}", "<html>Login</html>", #"{"ip":"bad","countryCode":"US"}"#, #"{"ip":"192.0.2.1","countryCode":"XX"}"#] {
            expect(await sample(.http(200, Data(payload.utf8))).state == .unknown, "bad payload: " + payload)
        }
        expect(await sample(.unavailable, .unavailable, .http(200, Data())).state == .unknown, "independent reachability")
        expect(await sample(.unavailable).state == .offline, "all probes unreachable")
        expect(await sample(.http(503, Data()), .http(429, Data())).state == .unknown, "outage is not a foreign exit")
        expect(ClaudeProcesses.nativeCLI("/usr/local/bin/claude", home: "/Users/test"), "native Claude CLI")
        expect(ClaudeProcesses.nativeCLI("/Users/test/.local/share/claude/versions/2.1.5", home: "/Users/test"), "versioned Claude CLI")
        expect(!ClaudeProcesses.nativeCLI("/Applications/Tools/claude-helper", home: "/Users/test"), "unrelated helper")
        print("PASS · adaptive dashboard sizing and reopening, Clash/TUN, independent polling, immediate protection, IPPure details, widget refresh, polling, updates, saved Wi-Fi, probes, incident timing, cancellation, opt-out and CLI matching")
        if CommandLine.arguments.contains("--live") {
            let reading = await EgressProbe().check(usingPrimary: true)
            print("Live HTTPS probe: \(reading.state.title) · \(reading.source) · \(reading.country)")
            if reading.country.isEmpty { exit(2) }
        }
    }
}
