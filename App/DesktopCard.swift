import AppKit
import SwiftUI

private struct DesktopCardView: View {
    @ObservedObject var monitor: Monitor
    let openDashboard: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 9) {
            EgressSummary(reading: monitor.reading)
            HStack {
                Label(monitor.reading.source == "Waiting for first check" ? "Checking…" :
                        monitor.reading.date.formatted(date: .omitted, time: .shortened), systemImage: "clock")
                    .monospacedDigit()
                Spacer()
                Button(action: openDashboard) {
                    Image(systemName: "arrow.up.right.square")
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Open EgressWatch")
                .help("Open EgressWatch")
            }
            .font(.callout)
            .foregroundStyle(.white.opacity(0.85))
        }
        .padding(17)
        .frame(width: 290, height: 154, alignment: .leading)
        .background { EgressBackdrop(state: monitor.reading.state) }
        .clipShape(RoundedRectangle(cornerRadius: 18))
    }
}

@MainActor final class DesktopCardController {
    private var panel: NSPanel?

    func display(_ enabled: Bool, monitor: Monitor, openDashboard: @escaping () -> Void) {
        guard enabled else { panel?.orderOut(nil); return }
        if panel == nil {
            let size = NSSize(width: 290, height: 154)
            let screen = NSScreen.main?.visibleFrame ?? .zero
            let frame = NSRect(x: screen.minX + 22, y: screen.maxY - size.height - 22, width: size.width, height: size.height)
            let card = NSPanel(contentRect: frame, styleMask: [.borderless, .nonactivatingPanel],
                               backing: .buffered, defer: false)
            card.title = "EgressWatch Desktop Card"
            card.isOpaque = false
            card.backgroundColor = .clear
            card.hasShadow = true
            card.hidesOnDeactivate = false
            card.isMovableByWindowBackground = true
            card.collectionBehavior = [.canJoinAllSpaces, .stationary, .ignoresCycle]
            card.level = NSWindow.Level(rawValue: Int(CGWindowLevelForKey(.desktopIconWindow)) + 1)
            card.contentView = NSHostingView(rootView: DesktopCardView(monitor: monitor, openDashboard: openDashboard))
            _ = card.setFrameUsingName("EgressWatchDesktopCard")
            card.setFrameAutosaveName("EgressWatchDesktopCard")
            panel = card
        }
        if panel?.isVisible == false { panel?.orderFrontRegardless() }
    }
}
