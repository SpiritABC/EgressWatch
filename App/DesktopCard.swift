import AppKit
import SwiftUI

struct DesktopCardView: View {
    @ObservedObject var monitor: Monitor
    let openDashboard: () -> Void
    let askStop: () -> Void
    var body: some View {
        let reading = monitor.reading
        VStack(alignment: .leading, spacing: 5) {
            CardReadout(reading: reading)
                .overlay(alignment: .topTrailing) {
                    Button(action: openDashboard) {
                        Image(systemName: "arrow.up.right.square").padding(3).contentShape(Rectangle())
                    }
                    .buttonStyle(.plain).foregroundStyle(.white.opacity(0.85))
                    .accessibilityLabel("Open EgressWatch").help("Open EgressWatch")
                }
            Spacer(minLength: 0)
            HStack(spacing: 5) {
                Label(reading.source == "Waiting for first check" ? "Checking…" :
                        reading.date.formatted(date: .omitted, time: .standard), systemImage: "clock")
                    .font(.system(size: 9.5, weight: .medium)).monospacedDigit().lineLimit(1)
                    .foregroundStyle(.white.opacity(0.82))
                Spacer(minLength: 1)
                Button(action: askStop) { CardActionLabel(quit: true) }
                    .buttonStyle(.plain).disabled(monitor.stopping)
                    .accessibilityLabel("Quit Claude")
                Button(action: monitor.refresh) { CardActionLabel(quit: false, busy: monitor.busy) }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Check IP and Clash now").help("Check public IP, Clash Verge and TUN now")
            }
        }
        .padding(13)
        .frame(width: 332, height: 166, alignment: .leading)
        .background { LiveGlobe(checking: monitor.busy, interrupted: reading.routeInterrupted) }
        .clipShape(RoundedRectangle(cornerRadius: 16))
        .overlay { RoundedRectangle(cornerRadius: 16).strokeBorder(.secondary.opacity(0.18)) }
    }
}

@MainActor final class DesktopCardController {
    private var panel: NSPanel?

    func display(_ enabled: Bool, monitor: Monitor, askStop: @escaping () -> Void, openDashboard: @escaping () -> Void) {
        guard enabled else { panel?.orderOut(nil); return }
        if panel == nil {
            let size = NSSize(width: 332, height: 166)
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
            card.contentView = NSHostingView(rootView: DesktopCardView(monitor: monitor, openDashboard: openDashboard, askStop: askStop))
            _ = card.setFrameUsingName("EgressWatchDesktopCard")
            card.setContentSize(size)
            card.setFrameAutosaveName("EgressWatchDesktopCard")
            panel = card
        }
        if panel?.isVisible == false { panel?.orderFrontRegardless() }
    }
}
