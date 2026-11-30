import AppKit
import SwiftUI
import ServiceManagement

extension Notification.Name {
    static let egressWatchDashboardClosed = Notification.Name("EgressWatch.dashboardClosed")
}

private struct DashboardHeight: PreferenceKey {
    static let defaultValue: CGFloat = 0
    static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) {
        value = max(value, nextValue())
    }
}

struct Dashboard: View {
    @ObservedObject var monitor: Monitor
    private static let networkControlWidth: CGFloat = 136
    let askStop: () -> Void
    @Environment(\.colorScheme) private var colorScheme
    // The command-line SDK ships the State wrapper without the newer State macro plug-in.
    private typealias EditorState<Value> = State<Value>
    @EditorState private var intervalText = ""
    private enum Interval: String { case ip = "IP", clash = "Clash" }
    @EditorState private var editingInterval: Interval? = nil
    @FocusState private var intervalFieldFocused: Bool

    private enum Section: String, CaseIterable {
        case status = "Status", network = "Network", automation = "Automation"
    }
    @EditorState private var section = Section.status
    var availableHeight: CGFloat?
    var reportHeight: ((CGFloat) -> Void)?

    init(monitor: Monitor, askStop: @escaping () -> Void) {
        self.monitor = monitor
        self.askStop = askStop
    }

    var body: some View {
        Group {
            if let availableHeight {
                GeometryReader { viewport in
                    // Choose the presentation against the display, not the previous
                    // window height. This lets new rows grow the window naturally.
                    ViewThatFits(in: .vertical) {
                        measured(content())
                        measured(content(tight: true))
                        measured(compactContent)
                    }
                    .frame(width: viewport.size.width, height: availableHeight, alignment: .top)
                }
            } else {
                content()
            }
        }
        .background(colorScheme == .dark ? Color(red: 0.105, green: 0.109, blue: 0.106)
                                        : Color(red: 0.955, green: 0.953, blue: 0.943))
        .onPreferenceChange(DashboardHeight.self) { height in
            if height > 0 { reportHeight?(height) }
        }
        .onReceive(NotificationCenter.default.publisher(for: .egressWatchDashboardClosed, object: monitor)) { _ in
            cancelInterval()
        }
    }

    private func measured<V: View>(_ view: V) -> some View {
        view.fixedSize(horizontal: false, vertical: true)
            .background(GeometryReader { proxy in
                Color.clear.preference(key: DashboardHeight.self, value: ceil(proxy.size.height))
            })
    }

    private var hasIncident: Bool {
        !monitor.activity.isEmpty || !monitor.clashActivity.isEmpty || monitor.remaining != nil
    }

    private func content(tight: Bool = false) -> some View {
        let rowInset: CGFloat = tight ? 4 : 10
        return VStack(spacing: 0) {
            statusCard
            VStack(alignment: .leading, spacing: tight ? 8 : 13) {
                if hasIncident { incident }
                ipDetails
                network(rowInset: rowInset)
                automation(rowInset: rowInset)
                actions
            }
            .padding(.horizontal, 20)
            .padding(.vertical, tight ? 8 : 14)
        }
    }

    private var compactContent: some View {
        VStack(alignment: .leading, spacing: 12) {
            Picker("Dashboard section", selection: $section) {
                ForEach(Section.allCases, id: \.self) { item in
                    Text(item.rawValue).tag(item)
                }
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .onChange(of: section) { _, _ in cancelInterval() }
            if hasIncident { incident }
            switch section {
            case .status:
                statusCard.clipShape(RoundedRectangle(cornerRadius: 10))
                ipDetails
            case .network:
                network()
            case .automation:
                automation()
            }
            actions
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
    }

    private func network(rowInset: CGFloat = 10) -> some View {
        group(title: "Network") {
            row("globe", inset: rowInset, title: "IP check interval", detail: intervalHint(.ip)) {
                intervalEditor(.ip)
            }
            rowSeparator
            row("point.3.connected.trianglepath.dotted", inset: rowInset, title: "Clash check interval", detail: intervalHint(.clash)) {
                intervalEditor(.clash)
            }
            rowSeparator
            row("wifi", inset: rowInset, title: "Recovery Wi-Fi", detail: monitor.loadingNetworks
                ? "Loading saved networks…" : "Tried when offline or outside the US.") { networkMenu }
            if !monitor.networksMessage.isEmpty {
                Text(monitor.networksMessage)
                    .font(.caption).foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.leading, 46).padding(.bottom, 9)
            }
        }
    }

    private func automation(rowInset: CGFloat = 10) -> some View {
        group(title: "Automation") {
            row("shield.lefthalf.filled", inset: rowInset, title: "Quit Claude on an unsafe exit",
                detail: "Quit Desktop and Code if the exit is still offline or outside the US 10 seconds after retrying Wi-Fi.") {
                Toggle("Quit Claude on an unsafe exit", isOn: $monitor.automatic)
                    .labelsHidden().toggleStyle(.switch).controlSize(.small)
            }
            rowSeparator
            row("bolt.shield", inset: rowInset, title: "Quit Claude on Clash failure",
                detail: "Immediately quit active Claude sessions if Clash Verge stops or TUN is off.") {
                Toggle("Quit Claude on Clash failure", isOn: $monitor.protectClash)
                    .labelsHidden().toggleStyle(.switch).controlSize(.small)
            }
            rowSeparator
            row("power", inset: rowInset, title: "Open at login") {
                Toggle("Open at login", isOn: Binding(get: {
                    monitor.login == .enabled || monitor.login == .requiresApproval
                }, set: monitor.setLogin))
                .labelsHidden().toggleStyle(.switch).controlSize(.small)
            }
            if monitor.login == .requiresApproval {
                Button("Allow in System Settings") { SMAppService.openSystemSettingsLoginItems() }
                    .buttonStyle(.link).font(.caption).padding(.leading, 46).padding(.bottom, 9)
            }
            if !monitor.loginMessage.isEmpty {
                Text(monitor.loginMessage).font(.caption).foregroundStyle(.secondary)
                    .padding(.leading, 46).padding(.bottom, 9)
            }
        }
    }

    private var statusCard: some View {
        DashboardHero(reading: monitor.reading, busy: monitor.busy, refresh: monitor.refresh)
            .background { LiveGlobe(checking: monitor.busy, interrupted: monitor.reading.routeInterrupted) }
    }

    private var incident: some View {
        HStack(alignment: .top, spacing: 9) {
            Image(systemName: monitor.remaining == nil ? "info.circle" : "timer")
                .foregroundStyle(monitor.remaining == nil ? Color.secondary : .orange)
            VStack(alignment: .leading, spacing: 4) {
                if let seconds = monitor.remaining {
                    Text(seconds > 0 ? "Final check in \(seconds)s before quitting Claude" : "Running final check…")
                        .fontWeight(.semibold)
                }
                if !monitor.activity.isEmpty { Text(monitor.activity).textSelection(.enabled) }
                if !monitor.clashActivity.isEmpty { Text(monitor.clashActivity).textSelection(.enabled) }
            }
        }
        .font(.callout)
        .fixedSize(horizontal: false, vertical: true)
    }

    private func group<Content: View>(title: String, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title).font(.system(size: 13, weight: .semibold))
                .foregroundStyle(.primary)
                .accessibilityAddTraits(.isHeader)
            VStack(alignment: .leading, spacing: 0, content: content)
                .padding(.horizontal, 12)
                .background { EgressSurface() }
                .clipShape(RoundedRectangle(cornerRadius: 10))
                .overlay { RoundedRectangle(cornerRadius: 10).strokeBorder(Color.secondary.opacity(0.14)) }
        }
    }

    private var rowSeparator: some View { Divider().padding(.leading, 39) }

    private func row<Control: View>(_ symbol: String, inset: CGFloat, title: String, detail: String = "",
                                   @ViewBuilder control: () -> Control) -> some View {
        HStack(spacing: 10) {
            Image(systemName: symbol)
                .font(.system(size: 14, weight: .medium))
                .foregroundStyle(.secondary)
                .frame(width: 29, height: 29)
                .background(Color.secondary.opacity(0.075), in: RoundedRectangle(cornerRadius: 7))
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 3) {
                Text(title).font(.system(size: 13, weight: .semibold))
                if !detail.isEmpty {
                    Text(detail).font(.caption).foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            Spacer(minLength: 5)
            control()
        }
        .padding(.vertical, inset)
    }

    private var numericInterval: Int? {
        guard let value = Int(intervalText.trimmingCharacters(in: .whitespacesAndNewlines)),
              (1...1440).contains(value) else { return nil }
        return value
    }

    private func intervalHint(_ interval: Interval) -> String {
        if editingInterval == interval && numericInterval == nil { return "Enter a whole number from 1 to 1,440." }
        if interval == .ip { return "Time between routine exit checks." }
        if let last = monitor.clash?.checkedAt {
            return "Local app and TUN · Checked " + last.formatted(date: .omitted, time: .standard)
        }
        return "Checks the local app and TUN mode."
    }

    private func applyInterval() {
        guard let value = numericInterval, let target = editingInterval else { return }
        switch target {
        case .ip: monitor.setPollMinutes(value)
        case .clash: monitor.setClashPollMinutes(value)
        }
        cancelInterval()
    }

    private func cancelInterval() {
        intervalFieldFocused = false
        editingInterval = nil
    }

    @ViewBuilder private func intervalEditor(_ target: Interval) -> some View {
        let minutes = target == .ip ? monitor.pollMinutes : monitor.clashPollMinutes
        if editingInterval == target {
            HStack(spacing: 6) {
                TextField("Minutes", text: $intervalText)
                    .textFieldStyle(.roundedBorder)
                    .multilineTextAlignment(.trailing)
                    .font(.system(.body, design: .monospaced))
                    .frame(width: 58)
                    .focused($intervalFieldFocused)
                    .onAppear { intervalFieldFocused = true }
                    .onSubmit { applyInterval() }
                    .onExitCommand(perform: cancelInterval)
                    .accessibilityLabel("\(target.rawValue) check interval in minutes")
                    .help("Enter 1 to 1,440 minutes")
                Text("min").font(.caption).foregroundStyle(.secondary)
                Button("Cancel", action: cancelInterval)
                    .keyboardShortcut(.cancelAction)
                Button("Apply", action: applyInterval)
                    .buttonStyle(.borderedProminent)
                    .disabled(numericInterval == nil)
            }
            .controlSize(.small)
        } else {
            HStack(spacing: 8) {
                Text("\(minutes) min")
                    .monospacedDigit()
                    .padding(.leading, 6)
                    .accessibilityLabel("Every \(minutes) minutes")
                Spacer(minLength: 0)
                Button("Edit") {
                    intervalText = String(minutes)
                    editingInterval = target
                }
                .controlSize(.small)
                .accessibilityLabel("Edit \(target.rawValue) check interval")
            }
            .frame(width: Self.networkControlWidth)
        }
    }

    private var ipDetails: some View {
        let reading = monitor.reading
        let details = reading.details
        return VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .firstTextBaseline) {
                Text("IP details").font(.system(size: 13, weight: .semibold)).foregroundStyle(.primary)
                    .accessibilityAddTraits(.isHeader)
                Spacer()
                if let details {
                    let sampled = details.checkedAt.formatted(
                        date: Calendar.current.isDateInToday(details.checkedAt) ? .omitted : .abbreviated,
                        time: .shortened)
                    let cached = reading.source != "IPPure" || reading.date.timeIntervalSince(details.checkedAt) > 2
                    Text(cached ? "IPPure · Last sampled \(sampled)" : "IPPure · \(sampled)")
                } else {
                    Text("No IPPure data")
                }
            }
            .font(.caption).foregroundStyle(.secondary)
            HStack(alignment: .top, spacing: 0) {
                detailValue("Type", value: details?.networkType)
                    .frame(maxWidth: .infinity, alignment: .leading)
                Divider().padding(.horizontal, 12)
                detailValue("City", value: details?.city)
                    .frame(maxWidth: .infinity, alignment: .leading)
                Divider().padding(.horizontal, 12)
                detailValue("Risk score", value: details?.riskScore.map { String($0) })
                    .frame(width: 84, alignment: .leading)
            }
            .fixedSize(horizontal: false, vertical: true)
            .padding(.horizontal, 14).padding(.vertical, 10)
            .background { EgressSurface() }
            .clipShape(RoundedRectangle(cornerRadius: 10))
            .overlay { RoundedRectangle(cornerRadius: 10).strokeBorder(Color.secondary.opacity(0.14)) }
        }
    }

    private func detailValue(_ title: String, value: String?) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(title).font(.caption).foregroundStyle(.secondary)
            Text(verbatim: value ?? "—")
                .font(.system(size: 14, weight: .semibold)).monospacedDigit()
                .foregroundStyle(value == nil ? .secondary : .primary)
                .lineLimit(2).fixedSize(horizontal: false, vertical: true)
                .help(value ?? "Unavailable from IPPure")
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(title)
        .accessibilityValue(value ?? "Unavailable from IPPure")
    }

    private var networkMenu: some View {
        RecoveryNetworkPicker(selection: $monitor.ssid, networks: monitor.savedNetworks,
                              loading: monitor.loadingNetworks, refresh: monitor.refreshNetworks)
            .frame(width: Self.networkControlWidth, height: 22)
    }

    private var actions: some View {
        HStack(spacing: 10) {
            Menu {
                Link("Net.Coffee · Claude IP", destination: URL(string: "https://ip.net.coffee/claude/")!)
                Link("IPPure · IP Lookup", destination: URL(string: "https://ippure.com/en/")!)
                Link("BrowserLeaks · DNS", destination: URL(string: "https://browserleaks.com/dns")!)
            } label: {
                Label("IP Check Sites", systemImage: "globe")
            }
            .menuStyle(.button)
            .fixedSize()
            .accessibilityLabel("IP Check Sites")

            Menu("More") {
                Button {
                    NotificationCenter.default.post(name: .egressWatchShowUpdates, object: nil)
                } label: {
                    Label("Check for Updates", systemImage: "arrow.down.circle")
                }
            }
            .menuStyle(.borderlessButton)
            .fixedSize()

            Spacer(minLength: 8)

            Button(action: askStop) {
                Label("Quit Claude…", systemImage: "power")
            }
            .disabled(monitor.stopping)
        }
        .labelStyle(.titleAndIcon)
        .controlSize(.regular)
    }
}


struct RecoveryNetworkPicker: NSViewRepresentable {
    @Binding var selection: String
    var networks: [String]
    var loading: Bool
    var refresh: () -> Void

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    func makeNSView(context: Context) -> NSPopUpButton {
        let button = NSPopUpButton(frame: .zero, pullsDown: false)
        button.setAccessibilityLabel("Recovery Wi-Fi")
        button.alignment = .left
        button.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        button.cell?.lineBreakMode = .byTruncatingMiddle
        context.coordinator.button = button
        return button
    }

    func updateNSView(_ button: NSPopUpButton, context: Context) {
        let coordinator = context.coordinator
        coordinator.picker = self
        var names = networks
        if !selection.isEmpty && !names.contains(selection) { names.append(selection) }
        if coordinator.names != names {
            let menu = NSMenu()
            menu.autoenablesItems = false
            for name in [""] + names {
                let item = menu.addItem(withTitle: name.isEmpty ? "Automatic" : name,
                                        action: #selector(Coordinator.choose(_:)), keyEquivalent: "")
                item.target = coordinator
                item.representedObject = name
            }
            menu.addItem(.separator())
            let refresh = menu.addItem(withTitle: "Refresh Saved Networks",
                                       action: #selector(Coordinator.refreshNetworks), keyEquivalent: "")
            refresh.target = coordinator
            button.menu = menu
            coordinator.names = names
        }
        button.lastItem?.isEnabled = !loading
        button.selectItem(at: button.indexOfItem(withRepresentedObject: selection))
        button.toolTip = selection.isEmpty ? "Let macOS choose a saved Wi-Fi network" : "Try \(selection) first"
    }

    func sizeThatFits(_ proposal: ProposedViewSize, nsView: NSPopUpButton, context: Context) -> CGSize? {
        proposal.replacingUnspecifiedDimensions(by: nsView.intrinsicContentSize)
    }

    @MainActor final class Coordinator: NSObject {
        var picker: RecoveryNetworkPicker
        var names: [String]?
        weak var button: NSPopUpButton?
        init(_ picker: RecoveryNetworkPicker) { self.picker = picker }

        @objc func choose(_ item: NSMenuItem) {
            guard let name = item.representedObject as? String else { return }
            picker.selection = name
        }

        @objc func refreshNetworks() {
            if let button { button.selectItem(at: button.indexOfItem(withRepresentedObject: picker.selection)) }
            picker.refresh()
        }
    }
}

struct DashboardHero: View {
    let reading: Reading
    let busy: Bool
    let refresh: () -> Void
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let waiting = reading.source == "Waiting for first check"
        VStack(alignment: .leading, spacing: 7) {
            Label("Public IP", systemImage: "globe")
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(.white.opacity(0.82))
            PublicIPAddress(reading: reading, size: .dashboard)
                .textSelection(.enabled)
            HStack(spacing: 7) {
                ExitLocation(reading: reading)
                ClashBadge(status: reading.clash)
            }
            HStack(spacing: 6) {
                Button(action: refresh) {
                    HStack(spacing: 5) {
                        if busy && !reduceMotion {
                            ProgressView().controlSize(.mini).colorScheme(.dark)
                        } else { Image(systemName: busy ? "hourglass" : "arrow.clockwise") }
                        Text(busy ? "Checking…" : "Check now")
                    }
                    .font(.system(size: 11, weight: .semibold))
                    .padding(.horizontal, 9).frame(height: 24)
                    .background(.white.opacity(0.13), in: Capsule())
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain).foregroundStyle(.white)
                .accessibilityLabel("Check IP and Clash now").help("Check public IP, Clash Verge and TUN now")
                Text(reading.source)
                    .fixedSize(horizontal: false, vertical: true)
                if !waiting {
                    Text("·")
                    Text(reading.date.formatted(date: .omitted, time: .standard)).monospacedDigit()
                        .accessibilityLabel("Last checked \(reading.date.formatted(date: .omitted, time: .standard))")
                }
            }
            .font(.caption).foregroundStyle(.white.opacity(0.80))
            .padding(.top, 5)
        }
        .padding(.horizontal, 22).padding(.vertical, 15)
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

struct LiveGlobe: View {
    let checking: Bool
    var interrupted = false
    private typealias CheckStart = State<Date?>
    @CheckStart private var checkStart: Date? = nil
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    private static let epoch = Date()

    var body: some View {
        WindowVisibility { visible in
            if visible && !reduceMotion {
                TimelineView(.animation(minimumInterval: 1.0/8)) { context in
                    GlobeArtwork(seconds: max(0, context.date.timeIntervalSince(Self.epoch)),
                                 checkProgress: checkStart.map { context.date.timeIntervalSince($0)/1.6 },
                                 interrupted: interrupted)
                }
            } else { GlobeArtwork(interrupted: interrupted) }
        }
        .onChange(of: checking, initial: true) { _, active in
            if active { checkStart = Date() }
        }
        .allowsHitTesting(false)
    }
}
