import AppKit
import SwiftUI

extension Checks {
    @MainActor static func recoveryNetworkPickerChecks() {
        let longSSID = "West Wing Production Wi-Fi 5 GHz"
        var selection = "Test Wi-Fi"
        var refreshCount = 0
        let picker = RecoveryNetworkPicker(
            selection: Binding(get: { selection }, set: { selection = $0 }),
            networks: [selection, longSSID], loading: false, refresh: { refreshCount += 1 })
        let host = NSHostingView(rootView: picker.frame(width: 136, height: 22))
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 136, height: 22),
                              styleMask: [.borderless], backing: .buffered, defer: false)
        window.contentView = host
        host.layoutSubtreeIfNeeded()

        func popUp(in view: NSView) -> NSPopUpButton? {
            if let button = view as? NSPopUpButton { return button }
            return view.subviews.lazy.compactMap { popUp(in: $0) }.first
        }
        guard let button = popUp(in: host), let menu = button.menu else { fatalError("Missing network picker") }
        func choose(_ title: String) {
            let index = menu.indexOfItem(withTitle: title)
            expect(index >= 0, "missing network menu item: " + title)
            button.selectItem(at: index)
            menu.performActionForItem(at: index)
        }
        expect(button.title == selection, "saved network is initially selected")
        choose(longSSID)
        expect(selection == longSSID, "network choice stores the complete SSID")
        choose("Refresh Saved Networks")
        expect(refreshCount == 1 && selection == longSSID && button.title == longSSID,
               "refresh runs once and restores the selected network")
        choose("Automatic")
        expect(selection.isEmpty && button.title == "Automatic", "automatic selection clears the preferred SSID")
    }
}
