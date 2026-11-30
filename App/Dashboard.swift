import SwiftUI
import ServiceManagement

extension ExitState {
    var tint: Color {
        switch self {
        case .us: return .green
        case .foreign: return .orange
        case .offline: return .red
        case .unknown: return .secondary
        }
    }
}

struct Dashboard: View {
    @ObservedObject var monitor: Monitor
    let askStop: () -> Void
    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack {
                VStack(alignment: .leading, spacing: 5) {
                    Text("Exit IP").font(.title2.bold())
                    Text(monitor.reading.source).foregroundStyle(.secondary)
                }
                Spacer()
                Button(action: monitor.refresh) { Image(systemName: "arrow.clockwise") }
                    .accessibilityLabel("Check Now")
                    .help("Check Now").disabled(monitor.busy)
            }
            HStack(spacing: 14) {
                Image(systemName: monitor.reading.state.symbol)
                    .font(.system(size: 35)).foregroundStyle(monitor.reading.state.tint)
                VStack(alignment: .leading, spacing: 5) {
                    Text(monitor.reading.state.title).font(.title3.bold())
                    if !monitor.reading.ip.isEmpty {
                        Text("\(monitor.reading.country)  ·  \(monitor.reading.ip)")
                            .font(.system(.body, design: .monospaced)).textSelection(.enabled)
                    }
                }
                Spacer()
                VStack(alignment: .trailing, spacing: 4) {
                    Text("Last checked")
                    Text(monitor.reading.source == "Waiting for first check" ? "—" : monitor.reading.date.formatted(date: .omitted, time: .standard))
                        .monospacedDigit()
                }.font(.caption).foregroundStyle(.secondary)
            }.padding(14).background(.quaternary.opacity(0.5), in: RoundedRectangle(cornerRadius: 12))
            if !monitor.activity.isEmpty { Text(monitor.activity).font(.callout).textSelection(.enabled) }
            if let seconds = monitor.remaining {
                Label(seconds > 0 ? "Final check in \(seconds)s before quitting Claude" : "Running final check…", systemImage: "timer")
                    .font(.callout.bold()).foregroundStyle(.orange)
            }
            Divider()
            Toggle("Automatically quit Claude if the problem persists", isOn: $monitor.automatic)
            Text("If a Wi-Fi retry leaves you offline or outside the US, EgressWatch waits 10 seconds and checks again before quitting Claude Desktop and your Claude Code sessions.")
                .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            TextField("Preferred Wi-Fi network", text: $monitor.ssid, prompt: Text("Leave blank to use a saved network"))
                .textFieldStyle(.roundedBorder)
            Toggle("Open at login", isOn: Binding(get: {
                monitor.login == .enabled || monitor.login == .requiresApproval
            }, set: monitor.setLogin))
            if monitor.login == .requiresApproval {
                Button("Open Login Items in System Settings") { SMAppService.openSystemSettingsLoginItems() }
            }
            if !monitor.loginMessage.isEmpty { Text(monitor.loginMessage).font(.caption).foregroundStyle(.secondary) }
            Divider()
            HStack {
                Menu("IP Check Sites") {
                    Link("Net.Coffee · Claude IP", destination: URL(string: "https://ip.net.coffee/claude/")!)
                    Link("IPPure · IP Lookup", destination: URL(string: "https://ippure.com/en/")!)
                    Link("BrowserLeaks · DNS", destination: URL(string: "https://browserleaks.com/dns")!)
                }.fixedSize()
                Spacer()
                Button("Quit Claude…", role: .destructive, action: askStop).disabled(monitor.stopping)
            }
        }.padding(22).frame(width: 440)
    }
}
