import SwiftUI
import ServiceManagement

struct Dashboard: View {
    @ObservedObject var monitor: Monitor
    let askStop: () -> Void
    @AppStorage("showDesktopCard") private var showDesktopCard = false

    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            statusCard
            if !monitor.activity.isEmpty || monitor.remaining != nil { incident }
            settings
            HStack {
                Toggle(isOn: $showDesktopCard) {
                    Label("Desktop Card", systemImage: "macwindow")
                }
                .toggleStyle(.button)
                .help("Show the live exit IP on your desktop")
                Menu {
                    Menu("IP Check Sites") {
                        Link("Net.Coffee · Claude IP", destination: URL(string: "https://ip.net.coffee/claude/")!)
                        Link("IPPure · IP Lookup", destination: URL(string: "https://ippure.com/en/")!)
                        Link("BrowserLeaks · DNS", destination: URL(string: "https://browserleaks.com/dns")!)
                    }
                    Button("Check for Updates…") {
                        NotificationCenter.default.post(name: .egressWatchShowUpdates, object: nil)
                    }
                } label: {
                    Image(systemName: "ellipsis.circle")
                }
                .menuStyle(.borderlessButton)
                .menuIndicator(.hidden)
                .fixedSize()
                .accessibilityLabel("More Actions")
                .help("More Actions")
                Spacer()
                Button(action: askStop) {
                    Label("Quit Claude…", systemImage: "power")
                }
                .disabled(monitor.stopping)
            }
            .controlSize(.regular)
            .padding(.horizontal, 3)
        }
        .padding(18)
        .frame(width: 498)
        .background(Color(nsColor: .windowBackgroundColor))
    }

    private var statusCard: some View {
        let reading = monitor.reading
        let waiting = reading.source == "Waiting for first check"
        return VStack(alignment: .leading, spacing: 0) {
            HStack {
                HStack(spacing: 6) {
                    Image(systemName: reading.state.symbol).foregroundStyle(reading.state.accent)
                    Text(reading.state == .foreign ? "Non-US exit" : "Public exit")
                        .font(.subheadline.weight(.semibold))
                }
                Spacer()
                Button(action: monitor.refresh) {
                    ZStack {
                        Capsule().fill(.white.opacity(0.10))
                        if monitor.busy {
                            ProgressView().controlSize(.small).colorScheme(.dark)
                        } else {
                            Image(systemName: "arrow.clockwise").font(.system(size: 12, weight: .semibold))
                        }
                    }
                    .frame(width: 32, height: 25)
                    .contentShape(Capsule())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Check Now")
                .help("Check Now")
                .disabled(monitor.busy)
            }
            Text(waiting ? "Checking exit…" : reading.regionName)
                .font(.system(size: 30, weight: .semibold, design: .rounded))
                .lineLimit(2)
                .padding(.top, 8)
            if !reading.ip.isEmpty {
                Text(reading.ip)
                    .font(.system(size: 15, weight: .medium, design: .monospaced))
                    .foregroundStyle(reading.state.accent)
                    .textSelection(.enabled)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.top, 3)
            }
            HStack(alignment: .lastTextBaseline, spacing: 8) {
                Text(reading.source).fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 4)
                if !waiting {
                    Text("Checked \(reading.date.formatted(date: .omitted, time: .standard))")
                        .monospacedDigit().fixedSize()
                }
            }
            .foregroundStyle(.white.opacity(0.79))
            .font(.caption)
            .padding(.top, 16)
        }
        .padding(.vertical, 14)
        .padding(.horizontal, 18)
        .foregroundStyle(.white)
        .background { EgressBackdrop(state: reading.state) }
        .clipShape(RoundedRectangle(cornerRadius: 14))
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
            }
        }
        .font(.callout)
        .padding(.horizontal, 6)
        .fixedSize(horizontal: false, vertical: true)
    }

    private var settings: some View {
        VStack(spacing: 0) {
            HStack(spacing: 11) {
                SettingIcon(symbol: "wifi")
                VStack(alignment: .leading, spacing: 4) {
                    Text("Recovery Wi-Fi").fontWeight(.semibold)
                    Text(monitor.loadingNetworks ? "Loading saved networks…" : "Tried when offline or outside the US.")
                        .font(.caption).foregroundStyle(.secondary)
                }
                Spacer(minLength: 4)
                networkMenu
            }
            .padding(.vertical, 14)

            if !monitor.networksMessage.isEmpty {
                Text(monitor.networksMessage)
                    .font(.caption).foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.leading, 41).padding(.bottom, 12)
            }
            Divider().padding(.leading, 41)
            HStack(spacing: 11) {
                SettingIcon(symbol: "shield.lefthalf.filled")
                VStack(alignment: .leading, spacing: 4) {
                    Text("Automatically quit Claude").fontWeight(.semibold)
                    Text("Quit Desktop and Code if you’re still offline or outside the US 10 seconds after a Wi-Fi retry.")
                        .font(.caption).foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: 7)
                Toggle("Automatically quit Claude", isOn: $monitor.automatic)
                    .labelsHidden().toggleStyle(.switch).controlSize(.small)
            }
            .padding(.vertical, 14)
            Divider().padding(.leading, 41)
            HStack(spacing: 11) {
                SettingIcon(symbol: "power")
                VStack(alignment: .leading, spacing: 4) {
                    Text("Open at login").fontWeight(.semibold)
                    if monitor.login == .requiresApproval {
                        Button("Allow in System Settings") { SMAppService.openSystemSettingsLoginItems() }
                            .buttonStyle(.link).font(.caption)
                    }
                    if !monitor.loginMessage.isEmpty {
                        Text(monitor.loginMessage).font(.caption).foregroundStyle(.secondary)
                    }
                }
                Spacer()
                Toggle("Open at login", isOn: Binding(get: {
                    monitor.login == .enabled || monitor.login == .requiresApproval
                }, set: monitor.setLogin))
                .labelsHidden().toggleStyle(.switch).controlSize(.small)
            }
            .padding(.vertical, 13)
        }
        .padding(.horizontal, 14)
        .background(colorScheme == .dark ? Color.white.opacity(0.05) : Color.white.opacity(0.78))
        .clipShape(RoundedRectangle(cornerRadius: 12))
        .overlay { RoundedRectangle(cornerRadius: 12).strokeBorder(.primary.opacity(0.09)) }
    }

    private var networkMenu: some View {
        Menu {
            Picker("Recovery Wi-Fi", selection: $monitor.ssid) {
                Text("Automatic").tag("")
                ForEach(monitor.savedNetworks, id: \.self) { name in
                    Text(verbatim: name).tag(name)
                }
            }
            .pickerStyle(.inline)
            Divider()
            Button("Refresh Saved Networks", action: monitor.refreshNetworks)
                .disabled(monitor.loadingNetworks)
        } label: {
            Text(verbatim: monitor.ssid.isEmpty ? "Automatic" : monitor.ssid)
                .lineLimit(1).truncationMode(.middle)
        }
        .frame(width: 150)
        .accessibilityLabel("Recovery Wi-Fi")
        .accessibilityValue(monitor.ssid.isEmpty ? "Automatic" : monitor.ssid)
        .help(monitor.ssid.isEmpty ? "Let macOS choose a saved Wi-Fi network" : "Try \(monitor.ssid) first")
    }
}

private struct SettingIcon: View {
    let symbol: String
    var body: some View {
        Image(systemName: symbol)
            .font(.system(size: 15, weight: .medium))
            .foregroundStyle(.secondary)
            .frame(width: 30, height: 30)
            .background(.primary.opacity(0.055), in: RoundedRectangle(cornerRadius: 8))
            .accessibilityHidden(true)
    }
}
