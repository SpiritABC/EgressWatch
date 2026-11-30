import AppKit
import SwiftUI

@MainActor final class DashboardWindow: NSWindow {
    private static let defaultWidth: CGFloat = 528
    private var visibleArea: NSRect = .zero
    private var measuredHeight: CGFloat?
    private let host: NSHostingView<Dashboard>

    init(rootView: Dashboard) {
        host = NSHostingView(rootView: rootView)
        // A usable initial size also covers the first run loop before SwiftUI
        // delivers the measured height of the selected presentation.
        super.init(contentRect: NSRect(x: 0, y: 0, width: Self.defaultWidth, height: 700),
                   styleMask: [.titled, .closable, .miniaturizable],
                   backing: .buffered, defer: false)
        title = "EgressWatch"
        titlebarSeparatorStyle = .none
        isReleasedWhenClosed = false
        host.sizingOptions = []
        contentView = host
        if let screen = NSScreen.main { fit(in: screen.visibleFrame) }
        center()
        NotificationCenter.default.addObserver(self, selector: #selector(screenParametersChanged),
                                               name: NSApplication.didChangeScreenParametersNotification, object: nil)
    }

    @objc private func screenParametersChanged() {
        if let screen = screen ?? NSScreen.main { fit(in: screen.visibleFrame) }
    }

    func fit(in visibleFrame: NSRect) {
        let area = visibleFrame.insetBy(dx: 0, dy: 8)
        let room = contentRect(forFrameRect: area)
        guard room.width > 0, room.height > 0 else { return }
        visibleArea = area
        if host.rootView.availableHeight != room.height {
            var dashboard = host.rootView
            dashboard.availableHeight = room.height
            dashboard.reportHeight = { [weak self] height in
                self?.measuredHeight = height
                self?.resizeToFit()
            }
            host.rootView = dashboard
        }
        resizeToFit()
    }

    private func resizeToFit() {
        let room = contentRect(forFrameRect: visibleArea)
        let size = NSSize(width: min(Self.defaultWidth, room.width),
                          height: min(measuredHeight ?? 700, room.height))
        guard size.width > 0, size.height > 0 else { return }
        var next = frameRect(forContentRect: NSRect(origin: .zero, size: size))
        next.origin.x = min(max(frame.minX, visibleArea.minX), visibleArea.maxX - next.width)
        next.origin.y = min(max(frame.maxY - next.height, visibleArea.minY), visibleArea.maxY - next.height)
        if next != frame { setFrame(next, display: true) }
    }
}
