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
    private var item: NSStatusItem!
    private var window: NSWindow?
    private var confirmation: NSAlert?
    private var observation: AnyCancellable?

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.accessory)
        let edit = NSMenu(title: "编辑")
        for (title, action, key) in [("剪切", "cut:", "x"), ("拷贝", "copy:", "c"), ("粘贴", "paste:", "v"), ("全选", "selectAll:", "a")] {
            edit.addItem(withTitle: title, action: Selector(action), keyEquivalent: key)
        }
        let menu = NSMenu()
        let editItem = NSMenuItem()
        menu.addItem(editItem)
        editItem.submenu = edit
        NSApp.mainMenu = menu
        item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        let actions = NSMenu()
        for (title, action) in [("打开 EgressWatch", #selector(showWindow)), ("立即检测", #selector(check)), ("关闭 Claude…", #selector(askStop))] {
            let entry = actions.addItem(withTitle: title, action: action, keyEquivalent: "")
            entry.target = self
        }
        actions.addItem(.separator())
        actions.addItem(withTitle: "退出 EgressWatch", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "")
        item.menu = actions
        observation = monitor.$reading.sink { [weak self] reading in
            self?.item.button?.image = NSImage(systemSymbolName: reading.state.symbol, accessibilityDescription: reading.state.title)
            self?.item.button?.title = " " + (reading.country.isEmpty ? reading.state.title : reading.country)
            self?.item.button?.toolTip = reading.state.title + " " + reading.ip
        }
        monitor.onIncident = { [weak self] in self?.showWindow() }
        monitor.start()
        if !UserDefaults.standard.bool(forKey: "hasLaunched") {
            UserDefaults.standard.set(true, forKey: "hasLaunched")
            showWindow()
        }
    }
    @objc func check() { monitor.refresh() }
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
        alert.messageText = "关闭正在运行的 Claude？"
        alert.informativeText = "将退出 Claude Desktop 和当前用户的 Claude Code 会话，进行中的任务可能被中断。"
        alert.addButton(withTitle: "取消")
        alert.addButton(withTitle: "关闭 Claude").hasDestructiveAction = true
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
