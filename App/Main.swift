import AppKit
import SwiftUI
import Combine
import WidgetKit

@main
@MainActor final class AppDelegate: NSObject, NSApplicationDelegate, NSWindowDelegate {
    static func main() {
        let app = NSApplication.shared
        let delegate = AppDelegate()
        app.delegate = delegate
        withExtendedLifetime(delegate) { app.run() }
    }
    let monitor = Monitor()
    private let updates = UpdateCenter()
    private let desktopCard = DesktopCardController()
    private var item: NSStatusItem!
    private var window: DashboardWindow?
    private var updatesWindow: NSWindow?
    private var confirmation: NSAlert?
    private var handledLaunchURL = false
    private var observation: AnyCancellable?
    private var updateObservation: AnyCancellable?
    private var intervalObservation: AnyCancellable?

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.accessory)
        let edit = NSMenu(title: "Edit")
        for (title, action, key) in [("Cut", "cut:", "x"), ("Copy", "copy:", "c"), ("Paste", "paste:", "v"), ("Select All", "selectAll:", "a")] {
            edit.addItem(withTitle: title, action: Selector(action), keyEquivalent: key)
        }
        let menu = NSMenu()
        let editItem = NSMenuItem()
        menu.addItem(editItem)
        editItem.submenu = edit
        NSApp.mainMenu = menu
        item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        let actions = NSMenu()
        for (title, action) in [("Open EgressWatch", #selector(showWindow)), ("Check Now", #selector(check)), ("Quit Claude…", #selector(askStop))] {
            let entry = actions.addItem(withTitle: title, action: action, keyEquivalent: "")
            entry.target = self
        }
        actions.addItem(.separator())
        let updateItem = actions.addItem(withTitle: "Check for Updates…", action: #selector(showUpdates), keyEquivalent: "")
        updateItem.target = self
        updateObservation = updates.$availableVersion.sink { version in
            updateItem.title = version.map { "Download EgressWatch \($0)…" } ?? "Check for Updates…"
        }
        actions.addItem(withTitle: "Quit EgressWatch", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "")
        item.menu = actions
        NotificationCenter.default.addObserver(self, selector: #selector(syncDesktopCard),
                                               name: UserDefaults.didChangeNotification, object: UserDefaults.standard)
        NotificationCenter.default.addObserver(self, selector: #selector(showUpdates),
                                               name: .egressWatchShowUpdates, object: nil)
        observation = monitor.$reading.sink { [weak self] reading in
            let clashText = reading.clash?.state.spokenStatus ?? "Clash Verge not checked yet"
            let symbol = reading.clash?.requiresClaudeQuit == true ? "exclamationmark.triangle.fill" : reading.state.symbol
            self?.item.button?.image = NSImage(systemSymbolName: symbol, accessibilityDescription: reading.state.title + ", " + clashText)
            self?.item.button?.title = " " + (reading.country.isEmpty ? reading.state.title : reading.country)
            self?.item.button?.toolTip = reading.state.title + " " + reading.ip + "\n" + clashText
        }
        monitor.onIncident = { [weak self] in self?.showWindow() }
        monitor.onReadingUpdated = { [weak self] reading in
            guard let self else { return }
            WidgetFeed.store(reading, minutes: self.monitor.pollMinutes, retryAfter: self.monitor.ippureRetryAfter)
        }
        intervalObservation = monitor.$pollMinutes.dropFirst().sink { [weak self] minutes in
            guard let self else { return }
            WidgetFeed.store(self.monitor.reading, minutes: minutes, retryAfter: self.monitor.ippureRetryAfter)
            WidgetCenter.shared.reloadTimelines(ofKind: "EgressWatchStatus")
        }
        monitor.start()
        syncDesktopCard()
        updates.start()
        if !UserDefaults.standard.bool(forKey: "hasLaunched") {
            // Launch Services delivers widget URLs during startup. Give that event
            // first choice of the initial window, including on a fresh install.
            DispatchQueue.main.async { [weak self] in
                guard let self, !self.handledLaunchURL else { return }
                self.showWindow()
            }
        }
    }
    @objc func check() { monitor.refresh() }
    @objc private func syncDesktopCard() {
        desktopCard.display(UserDefaults.standard.bool(forKey: "showDesktopCard"), monitor: monitor,
                            askStop: { [weak self] in self?.askStop() }) { [weak self] in
            self?.showWindow()
        }
    }
    @objc private func showUpdates() {
        if updatesWindow == nil {
            let window = NSWindow(contentViewController: NSHostingController(rootView: UpdatesView(center: updates)))
            window.title = "Software Updates"
            window.styleMask = [.titled, .closable]
            window.isReleasedWhenClosed = false
            window.center()
            updatesWindow = window
        }
        NSApp.activate(ignoringOtherApps: true)
        updatesWindow?.makeKeyAndOrderFront(nil)
        updates.check()
    }
    @objc func showWindow() {
        UserDefaults.standard.set(true, forKey: "hasLaunched")
        if window == nil {
            let view = Dashboard(monitor: monitor) { [weak self] in self?.askStop() }
            let window = DashboardWindow(rootView: view)
            window.delegate = self
            self.window = window
        }
        if let screen = window?.screen ?? NSScreen.main { window?.fit(in: screen.visibleFrame) }
        monitor.refreshLogin()
        NSApp.activate(ignoringOtherApps: true)
        window?.deminiaturize(nil)
        window?.makeKeyAndOrderFront(nil)
    }
    @objc func askStop() {
        guard !monitor.stopping else { return }
        if let confirmation {
            NSApp.activate(ignoringOtherApps: true)
            confirmation.window.makeKeyAndOrderFront(nil)
            return
        }

        let alert = NSAlert()
        alert.messageText = "Quit Claude?"
        alert.informativeText = "This will quit Claude Desktop and your Claude Code sessions. Any tasks in progress may be interrupted."
        let cancel = alert.addButton(withTitle: "Cancel")
        let quit = alert.addButton(withTitle: "Quit Claude")
        quit.hasDestructiveAction = true
        alert.layout()
        // A standalone panel keeps the dashboard closed and monitoring active.
        cancel.target = self
        cancel.action = #selector(cancelStop)
        cancel.keyEquivalent = "\u{1b}"
        quit.target = self
        quit.action = #selector(confirmStop)
        quit.keyEquivalent = ""
        let panel = alert.window
        panel.defaultButtonCell = cancel.cell as? NSButtonCell
        panel.delegate = self
        panel.level = .floating
        panel.collectionBehavior = [.moveToActiveSpace, .fullScreenAuxiliary]
        panel.center()
        confirmation = alert
        NSApp.activate(ignoringOtherApps: true)
        panel.makeKeyAndOrderFront(nil)
    }
    @objc private func cancelStop() { confirmation?.window.close() }

    @objc private func confirmStop() {
        guard confirmation != nil else { return }
        confirmation?.window.close()
        monitor.stopClaude()
    }

    func windowDidChangeScreen(_ notification: Notification) {
        guard let dashboard = notification.object as? DashboardWindow, let screen = dashboard.screen else { return }
        dashboard.fit(in: screen.visibleFrame)
    }

    func windowWillClose(_ notification: Notification) {
        guard let panel = notification.object as? NSWindow else { return }
        if panel === window {
            NotificationCenter.default.post(name: .egressWatchDashboardClosed, object: monitor)
        } else if panel === confirmation?.window {
            confirmation = nil
        }
    }

    func application(_ application: NSApplication, open urls: [URL]) {
        guard let url = urls.first, url.scheme == "egresswatch" else { return }
        handledLaunchURL = true
        switch url.host {
        case "close-claude": askStop()
        case "refresh-widget": monitor.refresh(reloadWidget: true)
        case "status": showWindow()
        default: break
        }
    }
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        if let confirmation { confirmation.window.makeKeyAndOrderFront(nil) }
        else { showWindow() }
        return true
    }
}
