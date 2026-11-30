import AppKit

extension Checks {
    @MainActor static func dashboardWindowChecks() async throws {
        let app = NSApplication.shared
        app.setActivationPolicy(.prohibited)
        let suite = "EgressWatch.dashboardWindowTests." + UUID().uuidString
        let defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite) }
        let monitor = Monitor(defaults: defaults, probeClash: { ClashStatus(state: .healthy, checkedAt: .now) },
                              quitClaudeImmediately: { fatalError("Unexpected protection action") })
        let window = DashboardWindow(rootView: Dashboard(monitor: monitor, askStop: { fatalError("Unexpected quit") }))
        window.alphaValue = 0
        defer { window.close() }

        func settle() async throws {
            try await Task.sleep(for: .milliseconds(60))
            window.contentView?.layoutSubtreeIfNeeded()
        }
        window.orderBack(nil)
        try await settle()
        guard let content = window.contentView else { fatalError("Missing dashboard") }
        expect(content.bounds.width > 0 && content.bounds.height > 200, "first open has a usable dashboard viewport")
        let firstSize = content.bounds.size
        window.close()
        window.orderBack(nil)
        try await settle()
        expect(window.isVisible && content.bounds.size == firstSize, "close and reopen preserve the dashboard size")

        window.fit(in: NSRect(x: 0, y: 0, width: 1440, height: 1000))
        monitor.refresh()
        try await settle()
        expect(monitor.clash?.state == .healthy && content.bounds.size == NSSize(width: 528, height: 720),
               "full-height dashboard stays open after an asynchronous status update")

        let shortDisplay = NSRect(x: 0, y: 0, width: 900, height: 500)
        window.fit(in: shortDisplay)
        try await settle()
        expect(window.frame.height <= shortDisplay.height && content.bounds.height > 200,
               "short display leaves room for both title bar and content")

        func scrollView(in view: NSView) -> NSScrollView? {
            if let scroll = view as? NSScrollView { return scroll }
            return view.subviews.lazy.compactMap { scrollView(in: $0) }.first
        }
        guard let scroll = scrollView(in: content), let document = scroll.documentView else {
            fatalError("Dashboard must remain scrollable on a short display")
        }
        expect(document.bounds.height > scroll.documentVisibleRect.height, "short viewport has overflow")
        let bottom = NSRect(x: 0, y: document.bounds.maxY - 1, width: 1, height: 1)
        document.scrollToVisible(bottom)
        try await settle()
        expect(scroll.documentVisibleRect.maxY >= bottom.midY, "dashboard footer is reachable on a short display")
    }
}
