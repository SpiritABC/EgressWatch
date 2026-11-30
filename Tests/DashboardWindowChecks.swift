import AppKit

extension Checks {
    @MainActor static func dashboardWindowChecks() async throws {
        NSApplication.shared.setActivationPolicy(.prohibited)
        recoveryNetworkPickerChecks()
        let suite = "EgressWatch.dashboardWindowTests." + UUID().uuidString
        let defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite) }
        var clashState = ClashStatus.State.healthy
        let monitor = Monitor(defaults: defaults, probeClash: {
            ClashStatus(state: clashState, checkedAt: .now)
        }, quitClaudeImmediately: { "Simulated protection action." })
        let window = DashboardWindow(rootView: Dashboard(monitor: monitor, askStop: { fatalError("Unexpected quit") }))
        window.alphaValue = 0
        defer { window.close() }

        func settle() async throws {
            window.contentView?.layoutSubtreeIfNeeded()
            try await Task.sleep(for: .milliseconds(100))
            window.contentView?.layoutSubtreeIfNeeded()
        }
        func hasScrollView(_ view: NSView) -> Bool {
            view is NSScrollView || view.subviews.contains(where: hasScrollView)
        }

        window.orderBack(nil)
        try await settle()
        guard let content = window.contentView else { fatalError("Missing dashboard") }
        expect(content.bounds.width > 0 && content.bounds.height > 200, "dashboard visible on first open")
        let firstSize = content.bounds.size
        window.close()
        window.orderBack(nil)
        try await settle()
        expect(window.isVisible && content.bounds.size == firstSize, "dashboard reopens at its content size")

        window.fit(in: NSRect(x: 0, y: 0, width: 1440, height: 1100))
        monitor.refresh()
        try await settle()
        let normal = content.bounds.size
        expect(normal.width == 528 && normal.height > 200 && !hasScrollView(content),
               "dashboard uses a visible, non-scrolling viewport")

        clashState = .tunOff
        monitor.refresh()
        try await settle()
        expect(!monitor.clashActivity.isEmpty && content.bounds.height > normal.height,
               "the window grows to fit a new protection notice")
        clashState = .healthy
        monitor.refresh()
        try await settle()
        expect(monitor.clashActivity.isEmpty && abs(content.bounds.height - normal.height) < 2,
               "the window shrinks back after the notice clears")

        for height in [680, 500] {
            let screen = NSRect(x: 0, y: 0, width: 900, height: height)
            window.fit(in: screen)
            try await settle()
            expect(window.frame.height <= screen.height && content.bounds.height > 200 && !hasScrollView(content),
                   "the dashboard fits a \(height)-point display without scrolling")
        }

        window.fit(in: NSRect(x: 0, y: 0, width: 1440, height: 1100))
        try await settle()
        expect(content.bounds.size == normal, "returning to a tall screen restores the full dashboard")
    }
}
