import AppKit
import SwiftUI
import Combine

@main
@MainActor final class AppDelegate: NSObject, NSApplicationDelegate {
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
    private var window: NSWindow?
    private var updatesWindow: NSWindow?
    private var confirmation: NSAlert?
    private var observation: AnyCancellable?
    private var updateObservation: AnyCancellable?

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
            self?.item.button?.image = NSImage(systemSymbolName: reading.state.symbol, accessibilityDescription: reading.state.title)
            self?.item.button?.title = " " + (reading.country.isEmpty ? reading.state.title : reading.country)
            self?.item.button?.toolTip = reading.state.title + " " + reading.ip
        }
        monitor.onIncident = { [weak self] in self?.showWindow() }
        monitor.start()
        syncDesktopCard()
        updates.start()
        if !UserDefaults.standard.bool(forKey: "hasLaunched") {
            UserDefaults.standard.set(true, forKey: "hasLaunched")
            showWindow()
        }
    }
    @objc func check() { monitor.refresh() }
    @objc private func syncDesktopCard() {
        desktopCard.display(UserDefaults.standard.bool(forKey: "showDesktopCard"), monitor: monitor) { [weak self] in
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
        if window == nil {
            let view = Dashboard(monitor: monitor) { [weak self] in self?.askStop() }
            let window = NSWindow(contentViewController: NSHostingController(rootView: view))
            window.title = "EgressWatch"
            window.styleMask = [.titled, .closable, .miniaturizable]
            window.isReleasedWhenClosed = false
            window.center()
            self.window = window
        }
        monitor.refreshLogin()
        NSApp.activate(ignoringOtherApps: true)
        window?.deminiaturize(nil)
        window?.makeKeyAndOrderFront(nil)
    }
    @objc func askStop() {
        showWindow()
        guard let window, confirmation == nil, !monitor.stopping else { return }
        let alert = NSAlert()
        alert.messageText = "Quit Claude?"
        alert.informativeText = "This will quit Claude Desktop and your Claude Code sessions. Any tasks in progress may be interrupted."
        alert.addButton(withTitle: "Cancel")
        alert.addButton(withTitle: "Quit Claude").hasDestructiveAction = true
        confirmation = alert
        alert.beginSheetModal(for: window) { [weak self] response in
            self?.confirmation = nil
            if response == .alertSecondButtonReturn { self?.monitor.stopClaude() }
        }
    }
    func application(_ application: NSApplication, open urls: [URL]) {
        guard let url = urls.first, url.scheme == "egresswatch" else { return }
        if url.host == "close-claude" { askStop() }
        else { showWindow(); check() }
    }
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        showWindow()
        return true
    }
}
