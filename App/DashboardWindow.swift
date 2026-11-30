import AppKit
import SwiftUI

@MainActor final class DashboardWindow: NSWindow {
    private static let preferredSize = NSSize(width: 528, height: 720)

    init(rootView: Dashboard) {
        super.init(contentRect: NSRect(origin: .zero, size: Self.preferredSize),
                   styleMask: [.titled, .closable, .miniaturizable],
                   backing: .buffered, defer: false)
        title = "EgressWatch"
        titlebarSeparatorStyle = .none
        isReleasedWhenClosed = false

        // The window owns the viewport. A ScrollView has a valid minimum height
        // of zero, so its intrinsic minimum must not determine the window size.
        let host = NSHostingView(rootView: rootView)
        host.sizingOptions = []
        contentView = host
        if let screen = NSScreen.main { fit(in: screen.visibleFrame) }
        center()
    }

    func fit(in visibleFrame: NSRect) {
        let room = contentRect(forFrameRect: visibleFrame.insetBy(dx: 0, dy: 8))
        let size = NSSize(width: min(Self.preferredSize.width, room.width),
                          height: min(Self.preferredSize.height, room.height))
        guard size.width > 0, size.height > 0, contentView?.bounds.size != size else { return }
        setContentSize(size)
    }
}
