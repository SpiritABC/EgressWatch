import AppKit
import SwiftUI

/// Stops decorative timelines while their AppKit hosting window is off screen.
struct WindowVisibility<Content: View>: View {
    private typealias Visibility = State<Bool>
    @Visibility private var visible = false
    @ViewBuilder var content: (Bool) -> Content

    var body: some View {
        content(visible).background {
            VisibilityProbe { value in
                if visible != value { visible = value }
            }
            .frame(width: 0, height: 0)
            .accessibilityHidden(true)
        }
    }
}

private struct VisibilityProbe: NSViewRepresentable {
    let report: (Bool) -> Void

    func makeNSView(context: Context) -> ProbeView {
        let view = ProbeView()
        view.report = report
        return view
    }

    func updateNSView(_ nsView: ProbeView, context: Context) { nsView.report = report }

    final class ProbeView: NSView {
        var report: ((Bool) -> Void)?

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            let center = NotificationCenter.default
            center.removeObserver(self, name: NSWindow.didChangeOcclusionStateNotification, object: nil)
            if let window {
                center.addObserver(self, selector: #selector(updateVisibility),
                                   name: NSWindow.didChangeOcclusionStateNotification, object: window)
            }
            updateVisibility()
        }

        @objc private func updateVisibility() {
            // AppKit may attach the view during a SwiftUI update.
            DispatchQueue.main.async { [weak self] in
                guard let self else { return }
                self.report?(self.window?.occlusionState.contains(.visible) == true)
            }
        }
    }
}
