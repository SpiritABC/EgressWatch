import CoreWLAN
import Foundation

enum WiFi {
    struct Result { let ok: Bool; let message: String }

    // networksetup can exit zero while printing an association failure. The monitor
    // independently verifies the egress after every attempt.
    private static func run(_ arguments: [String]) -> Result {
        let task = Process()
        task.executableURL = URL(fileURLWithPath: "/usr/sbin/networksetup")
        task.arguments = arguments
        let output = Pipe()
        task.standardOutput = output
        task.standardError = output
        do { try task.run() } catch { return Result(ok: false, message: error.localizedDescription) }
        let deadline = ProcessInfo.processInfo.systemUptime + 5
        while task.isRunning && ProcessInfo.processInfo.systemUptime < deadline {
            Thread.sleep(forTimeInterval: 0.05)
        }
        if task.isRunning {
            task.terminate()
            return Result(ok: false, message: "Wi-Fi 操作超时")
        }
        let data = output.fileHandleForReading.readDataToEndOfFile()
        let message = String(decoding: data, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)
        return Result(ok: task.terminationStatus == 0, message: message)
    }

    static func reconnect(preferred: String) -> String {
        guard let device = CWWiFiClient.shared().interface()?.interfaceName else { return "未找到 Wi-Fi 接口。" }
        let power = run(["-setairportpower", device, "on"])
        guard power.ok, power.message.isEmpty else { return "无法启用 Wi-Fi。\(power.message)" }
        var network = preferred.trimmingCharacters(in: .whitespacesAndNewlines)
        if network.isEmpty {
            let known = run(["-listpreferredwirelessnetworks", device])
            let names = known.message.split(whereSeparator: \.isNewline).dropFirst()
            network = names.first.map { $0.trimmingCharacters(in: .whitespacesAndNewlines) } ?? ""
        }
        guard !network.isEmpty, network != "<redacted>" else {
            return "已启用 Wi-Fi 并交由系统自动加入。可在设置中指定已保存的网络。"
        }
        let join = run(["-setairportnetwork", device, network])
        if join.ok && join.message.isEmpty { return "已请求加入「\(network)」，正在复查出口。" }
        return "加入「\(network)」未成功。\(join.message.prefix(160))"
    }
}
