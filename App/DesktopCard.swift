import AppKit
import SwiftUI

struct DesktopCardView: View {
    @ObservedObject var monitor: Monitor
    let openDashboard: () -> Void
    let askStop: () -> Void
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let reading = monitor.reading
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .top, spacing: 6) {
                EgressSummary(reading: reading)
                Button(action: openDashboard) {
                    Image(systemName: "arrow.up.right.square")
                        .padding(4).contentShape(Rectangle())
                }
                .buttonStyle(.plain).foregroundStyle(.white.opacity(0.85))
                .accessibilityLabel("Open EgressWatch").help("Open EgressWatch")
            }
            Spacer(minLength: 0)
            HStack(spacing: 7) {
                Label(reading.source == "Waiting for first check" ? "Checking…" :
                        reading.date.formatted(date: .omitted, time: .standard), systemImage: "clock")
                    .font(.system(size: 10, weight: .medium)).monospacedDigit()
                    .foregroundStyle(.white.opacity(0.82))
                Spacer(minLength: 1)
                Button("Quit Claude…", action: askStop)
                    .buttonStyle(.plain).disabled(monitor.stopping)
                Button(action: monitor.refresh) {
                    HStack(spacing: 4) {
                        if monitor.busy && !reduceMotion {
                            ProgressView().controlSize(.mini)
                        } else { Image(systemName: monitor.busy ? "hourglass" : "arrow.clockwise") }
                        Text(monitor.busy ? "Checking…" : "Check now")
                    }
                    .padding(.horizontal, 9).frame(height: 26)
                    .background(Color(red: 0.10, green: 0.20, blue: 0.29), in: Capsule())
                    .contentShape(Rectangle())
                    .fixedSize(horizontal: true, vertical: false)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Check IP now").help("Check IP now")
            }
            .font(.system(size: 11, weight: .semibold))
            .foregroundStyle(.white)
        }
        .padding(15)
        .frame(width: 320, height: 152, alignment: .leading)
        .background { LiveGlobe(checking: monitor.busy) }
        .clipShape(RoundedRectangle(cornerRadius: 16))
        .overlay { RoundedRectangle(cornerRadius: 16).strokeBorder(.secondary.opacity(0.18)) }
    }
}

@MainActor final class DesktopCardController {
    private var panel: NSPanel?

    func display(_ enabled: Bool, monitor: Monitor, askStop: @escaping () -> Void, openDashboard: @escaping () -> Void) {
        guard enabled else { panel?.orderOut(nil); return }
        if panel == nil {
            let size = NSSize(width: 320, height: 152)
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
