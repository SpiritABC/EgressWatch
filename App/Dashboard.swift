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
                    Text("网络出口").font(.title2.bold())
                    Text(monitor.reading.source).foregroundStyle(.secondary)
                }
                Spacer()
                Button(action: monitor.refresh) { Image(systemName: "arrow.clockwise") }
                    .help("立即检测").disabled(monitor.busy)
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
                    Text("上次检测")
                    Text(monitor.reading.source == "等待首次检测" ? "—" : monitor.reading.date.formatted(date: .omitted, time: .standard))
                        .monospacedDigit()
                }.font(.caption).foregroundStyle(.secondary)
            }.padding(14).background(.quaternary.opacity(0.5), in: RoundedRectangle(cornerRadius: 12))
            if !monitor.activity.isEmpty { Text(monitor.activity).font(.callout).textSelection(.enabled) }
            if let seconds = monitor.remaining {
                Label(seconds > 0 ? "\(seconds) 秒后复查，仍异常将关闭 Claude" : "正在最终复查出口…", systemImage: "timer")
                    .font(.callout.bold()).foregroundStyle(.orange)
            }
            Divider()
            Toggle("异常持续时自动关闭 Claude", isOn: $monitor.automatic)
            Text("Wi-Fi 重连后仍为非美国出口或无法联网时，等待 10 秒并再次确认。关闭范围包括 Claude Desktop 和当前用户的 Claude Code 会话。")
                .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            TextField("优先 Wi-Fi", text: $monitor.ssid, prompt: Text("留空使用系统已保存的网络"))
                .textFieldStyle(.roundedBorder)
            Toggle("登录 Mac 时自动启动", isOn: Binding(get: {
                monitor.login == .enabled || monitor.login == .requiresApproval
            }, set: monitor.setLogin))
            if monitor.login == .requiresApproval {
                Button("在系统设置中允许登录项") { SMAppService.openSystemSettingsLoginItems() }
            }
            if !monitor.loginMessage.isEmpty { Text(monitor.loginMessage).font(.caption).foregroundStyle(.secondary) }
            Divider()
            HStack {
                Menu("检测网站") {
                    Link("Net.Coffee · Claude IP", destination: URL(string: "https://ip.net.coffee/claude/")!)
                    Link("IPPure · IP 信息", destination: URL(string: "https://ippure.com/en/")!)
                    Link("BrowserLeaks · DNS", destination: URL(string: "https://browserleaks.com/dns")!)
                }.fixedSize()
                Spacer()
                Button("关闭 Claude…", role: .destructive, action: askStop).disabled(monitor.stopping)
            }
        }.padding(22).frame(width: 440)
    }
}
