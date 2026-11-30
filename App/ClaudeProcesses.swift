import AppKit
import Darwin

enum ClaudeProcesses {
    static let desktopID = "com.anthropic.claudefordesktop"

    struct Identity: Equatable {
        let pid: pid_t
        let seconds: UInt64
        let microseconds: UInt64
        let executable: String
    }

    static func executable(_ pid: pid_t) -> String? {
        var buffer = [CChar](repeating: 0, count: 4096)
        guard proc_pidpath(pid, &buffer, UInt32(buffer.count)) > 0 else { return nil }
        return String(cString: buffer)
    }

    static func nativeCLI(_ path: String, home: String) -> Bool {
        let url = URL(fileURLWithPath: path)
        if url.lastPathComponent == "claude" { return true }
        return url.deletingLastPathComponent().path == home + "/.local/share/claude/versions"
            && url.lastPathComponent.first?.isNumber == true
    }

    // Only inspect argv for a Node process owned by this user. Never log argv or read its environment.
    static func nodeRunsClaude(_ pid: pid_t) -> Bool {
        var mib: [Int32] = [CTL_KERN, KERN_PROCARGS2, pid]
        var length = 0
        guard sysctl(&mib, 3, nil, &length, nil, 0) == 0, length > 4 else { return false }
        var bytes = [UInt8](repeating: 0, count: length)
        guard sysctl(&mib, 3, &bytes, &length, nil, 0) == 0 else { return false }
        let argc = bytes.withUnsafeBytes { $0.loadUnaligned(as: Int32.self) }
        guard argc >= 2 else { return false }
        let data = bytes[4..<length]
        guard let execEnd = data.firstIndex(of: 0),
              let argvStart = data[execEnd...].firstIndex(where: { $0 != 0 }),
              let argv0End = data[argvStart...].firstIndex(of: 0) else { return false }
        let scriptBytes = data.dropFirst(argv0End + 1 - data.startIndex).prefix { $0 != 0 }
        let script = String(decoding: scriptBytes, as: UTF8.self)
        guard script.hasPrefix("/") else { return false }
        return URL(fileURLWithPath: script).resolvingSymlinksInPath().path.hasSuffix("/@anthropic-ai/claude-code/cli.js")
    }

    static func identity(_ pid: pid_t) -> Identity? {
        var info = proc_bsdinfo()
        let size = Int32(MemoryLayout.size(ofValue: info))
        guard proc_pidinfo(pid, PROC_PIDTBSDINFO, 0, &info, size) == size,
              info.pbi_uid == getuid(), let path = executable(pid) else { return nil }
        return Identity(pid: pid, seconds: info.pbi_start_tvsec, microseconds: info.pbi_start_tvusec, executable: path)
    }

    static func cliTargets() -> [Identity] {
        let count = Int(proc_listallpids(nil, 0))
        guard count > 0 else { return [] }
        var pids = [pid_t](repeating: 0, count: count + 128)
        let capacity = Int32(pids.count * MemoryLayout<pid_t>.stride)
        let actual = Int(proc_listallpids(&pids, capacity))
        guard actual > 0 else { return [] }
        return pids.prefix(min(actual, pids.count)).compactMap { pid in
            guard pid > 1, let target = identity(pid) else { return nil }
            let path = target.executable
            if nativeCLI(path, home: NSHomeDirectory()) { return target }
            if URL(fileURLWithPath: path).lastPathComponent == "node", nodeRunsClaude(pid) { return target }
            return nil
        }
    }

    /// Clash failure skips the IP recovery grace period. Revalidate ownership,
    /// executable and process start time immediately before sending each signal.
    @MainActor static func forceStopActive() -> String? {
        let desktop = NSRunningApplication.runningApplications(withBundleIdentifier: desktopID)
            .compactMap { identity($0.processIdentifier) }
        let targets = desktop + cliTargets()
        guard !targets.isEmpty else { return nil }
        let failed = forceStop(targets)
        if failed > 0 { return "Could not stop all active Claude processes." }
        return "Sent an immediate quit to active Claude processes."
    }

    static func forceStop(_ targets: [Identity]) -> Int {
        var failures = 0
        for target in targets where identity(target.pid) == target {
            if kill(target.pid, SIGKILL) != 0 && errno != ESRCH { failures += 1 }
        }
        return failures
    }

    @MainActor static func stop() async -> String {
        let apps = NSRunningApplication.runningApplications(withBundleIdentifier: desktopID)
        let cli = cliTargets()
        let total = apps.count + cli.count
        guard total > 0 else { return "No running Claude Desktop or Claude Code sessions found." }
        for app in apps { _ = app.terminate() }
        for target in cli where identity(target.pid) == target { _ = kill(target.pid, SIGTERM) }
        try? await Task.sleep(for: .seconds(2))
        for app in apps where !app.isTerminated { _ = app.forceTerminate() }
        for target in cli where identity(target.pid) == target { _ = kill(target.pid, SIGKILL) }
        try? await Task.sleep(for: .milliseconds(400))
        let remaining = apps.filter { !$0.isTerminated }.count + cli.filter { identity($0.pid) == $0 }.count
        if remaining == 0 {
            return total == 1 ? "Stopped one Claude process." : "Stopped \(total) Claude processes."
        }
        return remaining == 1 ? "One Claude process is still running." : "\(remaining) Claude processes are still running."
    }
}
