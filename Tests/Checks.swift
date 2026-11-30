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

    static func main() async {
        incidentChecks()
        func sample(_ first: ProbeReply, _ second: ProbeReply = .unavailable, _ control: ProbeReply = .unavailable) async -> Reading {
            await EgressProbe { url in
                if url == EgressProbe.primary { return first }
                if url == EgressProbe.backup { return second }
                return control
            }.check()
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
        print("PASS · probes, incident timing, cancellation, opt-out and CLI matching")
        if CommandLine.arguments.contains("--live") {
            let reading = await EgressProbe().check()
            print("Live HTTPS probe: \(reading.state.title) · \(reading.source) · \(reading.country)")
            if reading.country.isEmpty { exit(2) }
        }
    }
}
