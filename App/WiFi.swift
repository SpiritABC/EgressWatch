import CoreWLAN
import Foundation

enum WiFi {
    struct Result {
        let ok: Bool
        let output: String
        var message: String { output.trimmingCharacters(in: .whitespacesAndNewlines) }
    }

    struct SavedNetworks {
        let names: [String]
        let message: String
    }

    static func savedNetworks() -> SavedNetworks {
        guard let interface = CWWiFiClient.shared().interface(), let device = interface.interfaceName else {
            return SavedNetworks(names: [], message: "No Wi-Fi interface found.")
        }
        let result = run(["-listpreferredwirelessnetworks", device])
        return savedNetworks(from: result) {
            interface.configuration()?.networkProfiles.array.compactMap { ($0 as? CWNetworkProfile)?.ssid } ?? []
        }
    }

    static func savedNetworks(from result: Result, fallback: () -> [String]) -> SavedNetworks {
        // networksetup prefixes each SSID with a single tab. Leading or trailing
        // spaces after that tab are part of the actual network name.
        let lines = result.output.split(whereSeparator: \.isNewline)
        var names = result.ok ? lines.filter { $0.first == "\t" }.map { String($0.dropFirst()) } : []
        let hidden = ["<redacted>", "<private>", "<unknown ssid>"]
        if names.isEmpty || names.contains(where: { hidden.contains($0.lowercased()) || $0.isEmpty }) {
            names += fallback()
        }
        var seen = Set<String>()
        let usable = names.filter { !$0.isEmpty && !hidden.contains($0.lowercased()) && seen.insert($0).inserted }
        if !usable.isEmpty { return SavedNetworks(names: usable, message: "") }
        let empty = result.ok && (lines.first?.hasPrefix("Preferred networks on ") == true || result.message.hasSuffix(" has no preferred networks."))
        let message = empty && names.isEmpty ? "No saved Wi-Fi networks found." : "macOS could not provide saved network names."
        return SavedNetworks(names: [], message: message)
    }

    // networksetup can exit zero while printing an association failure. The monitor
    // independently verifies the egress after every attempt.
    private static func run(_ arguments: [String]) -> Result {
        let task = Process()
        task.executableURL = URL(fileURLWithPath: "/usr/sbin/networksetup")
        task.arguments = arguments
        let output = Pipe()
        task.standardOutput = output
        task.standardError = output
        do { try task.run() } catch { return Result(ok: false, output: error.localizedDescription) }
        let deadline = ProcessInfo.processInfo.systemUptime + 5
        while task.isRunning && ProcessInfo.processInfo.systemUptime < deadline {
            Thread.sleep(forTimeInterval: 0.05)
        }
        if task.isRunning {
            task.terminate()
            return Result(ok: false, output: "Wi-Fi request timed out.")
        }
        let data = output.fileHandleForReading.readDataToEndOfFile()
        return Result(ok: task.terminationStatus == 0, output: String(decoding: data, as: UTF8.self))
    }

    static func reconnect(preferred: String) -> String {
        guard let device = CWWiFiClient.shared().interface()?.interfaceName else { return "No Wi-Fi interface found." }
        let power = run(["-setairportpower", device, "on"])
        guard power.ok, power.message.isEmpty else { return "Could not turn on Wi-Fi. \(power.message)" }
        guard !preferred.isEmpty else {
            return "Wi-Fi is on. macOS will try to join a saved network."
        }
        let join = run(["-setairportnetwork", device, preferred])
        if join.ok && join.message.isEmpty { return "Asked macOS to join “\(preferred)”. Checking the exit IP again." }
        return "Could not join “\(preferred)”. \(join.message.prefix(160))"
    }
}
