import Foundation

extension Checks {
    @MainActor static func clashMonitorChecks() async throws {
        let oldFeed = Data(#"{"reading":{"state":"us","ip":"192.0.2.1","country":"US","source":"IPPure","date":0},"minutes":60}"#.utf8)
        let migrated = try JSONDecoder().decode(WidgetFeed.self, from: oldFeed)
        expect(migrated.reading.clash == nil && migrated.reading.clashValidUntil == nil,
               "older shared snapshots load with unchecked Clash status")

        var clock = ClashSchedule()
        expect(clock.minutes == 1 && clock.take(at: 0), "initial local check")
        clock.requestCheck()
        expect(clock.take(at: 17) && !clock.take(at: 59) && clock.take(at: 60),
               "manual Clash checks preserve the next automatic check")
        clock.setMinutes(2)
        expect(!clock.take(at: 179) && clock.take(at: 180), "Clash interval edits apply independently")
        clock.resetAfterSleep()
        expect(clock.take(at: 181), "check immediately on wake")

        let suite = "EgressWatch.clashMonitorTests." + UUID().uuidString
        let defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite) }
        var state = ClashStatus.State.healthy
        var probes = 0
        var stops = 0
        let monitor = Monitor(defaults: defaults, probeClash: {
            probes += 1
            return ClashStatus(state: state, checkedAt: Date())
        }, quitClaudeImmediately: {
            stops += 1
            return "Simulated enforcement."
        })
        func settle() async {
            for _ in 0..<200 {
                if !monitor.busy { return }
                try? await Task.sleep(for: .milliseconds(5))
            }
            fatalError("Clash check did not complete")
        }

        monitor.refresh(reloadWidget: true)
        await settle()
        expect(probes == 1 && stops == 0 && monitor.clash?.state == .healthy,
               "widget checks Clash even without a network path")
        for sample in [ClashStatus.State.unavailable, .notRunning, .tunOff, .tunOff] {
            state = sample
            monitor.refresh()
            await settle()
        }
        expect(probes == 5 && stops == 3 && !monitor.clashActivity.isEmpty,
               "confirmed failures enforce on every check, including newly started Claude sessions")
        monitor.protectClash = false
        monitor.refresh()
        await settle()
        expect(stops == 3 && monitor.clashActivity.isEmpty, "opt out preserves detection")
        monitor.setClashPollMinutes(17)
        expect(monitor.pollMinutes == 60 && defaults.integer(forKey: "clashPollMinutes") == 17,
               "Clash polling cannot affect the public-IP schedule")
        let restored = Monitor(defaults: defaults)
        expect(restored.clashPollMinutes == 17 && !restored.protectClash, "independent settings persist")

        // Use only a child owned by this test. Exercise stale PID rejection and
        // the actual immediate signal without touching a user session.
        let child = Process()
        child.executableURL = URL(fileURLWithPath: "/bin/sleep")
        child.arguments = ["20"]
        try child.run()
        defer { if child.isRunning { child.terminate() } }
        guard let id = ClaudeProcesses.identity(child.processIdentifier) else { fatalError("missing test child") }
        let stale = ClaudeProcesses.Identity(pid: id.pid, seconds: id.seconds + 1,
                                            microseconds: id.microseconds, executable: id.executable)
        expect(ClaudeProcesses.forceStop([stale]) == 0 && child.isRunning, "stale identity rejected")
        expect(ClaudeProcesses.forceStop([id]) == 0, "signal sent to selected child")
        child.waitUntilExit()
        expect(child.terminationReason == .uncaughtSignal && child.terminationStatus == SIGKILL,
               "confirmed guard failure uses an immediate kill")
    }
}
