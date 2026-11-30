import AppKit
import Darwin

enum ClashProbe {
    private static let bundleIDs = ["io.github.clash-verge-rev.clash-verge-rev", "top.gydi.clashverge"]

    private struct Instance: Hashable {
        let bundleID: String
        let pid: pid_t
    }

    @MainActor private static func running() -> Set<Instance> {
        Set(bundleIDs.flatMap { id in
            NSRunningApplication.runningApplications(withBundleIdentifier: id)
                .filter { !$0.isTerminated }
                .map { Instance(bundleID: id, pid: $0.processIdentifier) }
        })
    }

    static func check() async -> ClashStatus {
        let before = await running()
        guard before.count == 1, let app = before.first else {
            return ClashStatus(state: before.isEmpty ? .notRunning : .unavailable, checkedAt: .now)
        }
        let state = await Task.detached(priority: .utility) { query(bundleID: app.bundleID) }.value
        let after = await running()
        let verified: ClashStatus.State
        if after.isEmpty { verified = .notRunning }
        else if after == before { verified = state }
        else { verified = .unavailable }
        return ClashStatus(state: verified, checkedAt: .now)
    }

    private struct RuntimeConfig: Decodable {
        struct Tun: Decodable { let enable: Bool }
        let tun: Tun
    }

    static func tunEnabled(in data: Data) -> Bool? {
        (try? JSONDecoder().decode(RuntimeConfig.self, from: data))?.tun.enable
    }

    static func resolve(_ observations: [Bool], switchEnabled: Bool?) -> ClashStatus.State {
        if switchEnabled == false { return .tunOff }
        // An old core can still be alive while Verge changes core or service mode.
        // Conflicting active controllers cannot establish which TUN is in use.
        guard let enabled = observations.first, observations.allSatisfy({ $0 == enabled }) else { return .unavailable }
        return enabled ? .healthy : .tunOff
    }

    private static func query(bundleID: String) -> ClashStatus.State {
        let directory = FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/Application Support").appendingPathComponent(bundleID)
        // config.yaml contains the controller settings. The generated full profile may
        // contain proxy credentials; do not load it to discover the controller.
        let config = (try? String(contentsOf: directory.appendingPathComponent("config.yaml"), encoding: .utf8)) ?? ""
        let preferences = (try? String(contentsOf: directory.appendingPathComponent("verge.yaml"), encoding: .utf8)) ?? ""
        let tunSwitch = scalar("enable_tun_mode", in: preferences).flatMap { Bool($0) }
        let uid = getuid()
        var candidates = [String]()
        if bundleID == bundleIDs[0] {
            candidates += ["/var/run/clash-verge-service/users/\(uid)/verge-mihomo.sock",
                           FileManager.default.temporaryDirectory.appendingPathComponent("verge-mihomo.sock").path,
                           "/tmp/verge/verge-mihomo.sock"]
        }
        if let configured = scalar("external-controller-unix", in: config), configured.hasPrefix("/") {
            candidates.append(configured)
        }
        var visited = Set<String>()
        var observations = [Bool]()
        for path in candidates {
            let canonical = URL(fileURLWithPath: path).resolvingSymlinksInPath().path
            guard visited.insert(canonical).inserted, isLocalSocket(canonical, uid: uid) else { continue }
            if let answer = readConfig(socket: canonical) { observations.append(answer) }
        }
        if !observations.isEmpty || tunSwitch == false {
            return resolve(observations, switchEnabled: tunSwitch)
        }

        // Older builds can expose only the loopback HTTP controller. A custom
        // LAN/remote controller must never receive this local health check.
        guard bundleID != bundleIDs[0] || scalar("enable_external_controller", in: preferences) == "true",
              let controller = scalar("external-controller", in: config),
              let port = loopbackPort(controller) else { return .unavailable }
        let secret = scalar("secret", in: config) ?? ""
        guard secret.utf8.count <= 4096, secret.utf8.allSatisfy({ $0 >= 32 && $0 != 127 }) else { return .unavailable }
        let result = readConfig(socket: nil, port: port, ipv6: controller.hasPrefix("[::1]"), secret: secret)
        return resolve(result.map { [$0] } ?? [], switchEnabled: tunSwitch)
    }

    private static func isLocalSocket(_ path: String, uid: uid_t) -> Bool {
        var info = stat()
        return lstat(path, &info) == 0 && (info.st_mode & S_IFMT) == S_IFSOCK
            && (info.st_uid == uid || info.st_uid == 0)
    }

    static func loopbackPort(_ endpoint: String) -> Int? {
        let prefixes = ["127.0.0.1:", "localhost:", "[::1]:"]
        guard let prefix = prefixes.first(where: endpoint.hasPrefix) else { return nil }
        let raw = endpoint.dropFirst(prefix.count)
        guard !raw.isEmpty, raw.utf8.allSatisfy({ (48...57).contains($0) }),
              let port = Int(raw), (1...65535).contains(port) else { return nil }
        return port
    }

    /// Reads the top-level scalar forms written by Verge's YAML serializer.
    static func scalar(_ key: String, in yaml: String) -> String? {
        for line in yaml.split(whereSeparator: \.isNewline) where line.hasPrefix(key + ":") {
            let raw = line.dropFirst(key.count + 1).trimmingCharacters(in: .whitespaces)
            if raw.hasPrefix("\"") {
                return try? JSONDecoder().decode(String.self, from: Data(raw.utf8))
            }
            if raw.hasPrefix("'") {
                guard raw.count >= 2, raw.hasSuffix("'") else { return nil }
                return String(raw.dropFirst().dropLast()).replacingOccurrences(of: "''", with: "'")
            }
            return raw.components(separatedBy: " #").first
        }
        return nil
    }

    private static func readConfig(socket: String?, port: Int = 0, ipv6: Bool = false, secret: String = "") -> Bool? {
        let curl = Process()
        curl.executableURL = URL(fileURLWithPath: "/usr/bin/curl")
        var args = ["-q", "--silent", "--fail", "--max-time", "1.5", "--max-filesize", "131072",
                    "--noproxy", "*", "--proto", "=http", "--write-out", "%{http_code}"]
        let input = Pipe()
        if let socket {
            args += ["--unix-socket", socket, "http://localhost/configs"]
        } else {
            if !secret.isEmpty { args += ["--header", "@-"] }
            args.append("http://\(ipv6 ? "[::1]" : "127.0.0.1"):\(port)/configs")
        }
        let output = Pipe()
        curl.arguments = args
        curl.standardInput = input
        curl.standardOutput = output
        curl.standardError = FileHandle.nullDevice
        do {
            try curl.run()
            // Pass authorization through stdin, never argv, process environment, or logs.
            if !secret.isEmpty { try input.fileHandleForWriting.write(contentsOf: Data("Authorization: Bearer \(secret)\n".utf8)) }
            try input.fileHandleForWriting.close()
            let data = try output.fileHandleForReading.readToEnd()
            curl.waitUntilExit()
            guard curl.terminationStatus == 0, let data, data.suffix(3).elementsEqual("200".utf8) else { return nil }
            return tunEnabled(in: data.dropLast(3))
        } catch {
            try? input.fileHandleForWriting.close()
            return nil
        }
    }
}
