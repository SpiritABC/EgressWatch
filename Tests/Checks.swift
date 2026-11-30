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
        expect(!policy.reservePrimary(at: t.addingTimeInterval(3)), "path and manual check respect primary quota")
        expect(policy.routineDelay(after: t, at: t, networkAvailable: true) == 3600, "healthy hourly cadence")
        expect(policy.routineDelay(after: t.addingTimeInterval(60), at: t.addingTimeInterval(60), networkAvailable: true) == 3540, "event probe preserves original primary deadline")
        policy.minutes = 120
        expect(!policy.reservePrimary(at: t.addingTimeInterval(3600)), "longer interval moves the deadline")
        policy.minutes = 0
        expect(policy.minutes == 1 && policy.reservePrimary(at: t.addingTimeInterval(60)), "shorter interval and lower bound")
        let blockedUntil = t.addingTimeInterval(10_000)
        policy.rateLimited(until: blockedUntil, at: t)
        let restarted = PollSchedule(defaults: UserDefaults(suiteName: suite)!)
        expect(!restarted.reservePrimary(at: blockedUntil.addingTimeInterval(-1)), "429 survives relaunch and manual checks")
        expect(restarted.routineDelay(after: t, at: t, networkAvailable: true) == 60, "fallback uses configured interval during cooldown")
        expect(restarted.reservePrimary(at: blockedUntil), "429 expires")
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
            expect(url == EgressProbe.backup, "widget and fast verification must never contact IPPure")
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

    static func widgetChecks() async throws {
        actor Requests {
            var count = 0
            func fresh() -> Reading {
                count += 1
                return Reading(state: .us, ip: "192.0.2.\(count)", country: "US", source: "Cloudflare")
            }
        }
        let suite = "EgressWatch.widgetTests." + UUID().uuidString
        let defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite) }
        let requests = Requests()
        let widget = WidgetReadings(defaults: defaults) { await requests.fresh() }
        let initial = await widget.check()
        let t = Date(timeIntervalSince1970: 1_800_000_000)
        let firstDue = widget.nextAutomaticDate(at: t)
        let tapped = await widget.check()
        expect(initial.ip != tapped.ip && firstDue == t.addingTimeInterval(3600), "manual widget reload always fetches")
        let reopened = WidgetReadings(defaults: UserDefaults(suiteName: suite)!) { await requests.fresh() }
        expect(reopened.nextAutomaticDate(at: t.addingTimeInterval(100)) == firstDue, "manual reload leaves automatic widget time unchanged after restart")
        expect(reopened.nextAutomaticDate(at: firstDue.addingTimeInterval(10)) == firstDue.addingTimeInterval(3600), "late widget update preserves hourly anchor")
        expect(await requests.count == 2, "separate timeline requests each fetch")
    }

    static func main() async throws {
        incidentChecks()
        await pollingChecks()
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
        print("PASS · widget refresh, polling, updates, saved Wi-Fi, probes, incident timing, cancellation, opt-out and CLI matching")
        if CommandLine.arguments.contains("--live") {
            let reading = await EgressProbe().check(usingPrimary: true)
            print("Live HTTPS probe: \(reading.state.title) · \(reading.source) · \(reading.country)")
            if reading.country.isEmpty { exit(2) }
        }
    }
}
