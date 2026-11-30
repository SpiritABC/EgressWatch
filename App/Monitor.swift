import AppKit
import Combine
import Network
import ServiceManagement
import WidgetKit

@MainActor final class Monitor: ObservableObject {
    @Published private(set) var reading = Reading(state: .unknown, source: "Waiting for first check")
    @Published private(set) var busy = false
    @Published private(set) var activity = ""
    @Published private(set) var remaining: Int?
    @Published private(set) var stopping = false
    @Published var automatic = UserDefaults.standard.bool(forKey: "automatic") {
        didSet {
            UserDefaults.standard.set(automatic, forKey: "automatic")
            if !automatic { incident.cancelAutomatic(); remaining = nil }
        }
    }
    @Published var ssid = UserDefaults.standard.string(forKey: "ssid") ?? "" {
        didSet { UserDefaults.standard.set(ssid, forKey: "ssid") }
    }
    @Published private(set) var savedNetworks: [String] = []
    @Published private(set) var loadingNetworks = false
    @Published private(set) var networksMessage = ""
    @Published private(set) var login = SMAppService.mainApp.status
    @Published private(set) var loginMessage = ""
    var onIncident: (() -> Void)?
    private var incident = Incident()
    private let path = NWPathMonitor()
    private var network: NWPath.Status?
    private var revision = 0
    private var next: Double = 0
    private var timer: Timer?
    private var asleep = false
    private var now: Double { ProcessInfo.processInfo.systemUptime }

    func start() {
        refreshNetworks()
        path.pathUpdateHandler = { [weak self] route in
            Task { @MainActor in
                guard let self else { return }
                self.network = route.status
                self.invalidate()
            }
        }
        path.start(queue: DispatchQueue(label: "EgressWatch.path"))
        timer = Timer.scheduledTimer(withTimeInterval: 0.5, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.tick() }
        }
        let center = NSWorkspace.shared.notificationCenter
        center.addObserver(self, selector: #selector(sleeping), name: NSWorkspace.willSleepNotification, object: nil)
        center.addObserver(self, selector: #selector(waking), name: NSWorkspace.didWakeNotification, object: nil)
    }
    @objc private func sleeping() { asleep = true; revision += 1; incident.reset(); remaining = nil }
    @objc private func waking() { asleep = false; invalidate() }

    private func invalidate() { revision += 1; next = 0; tick() }
    func refresh() { next = 0; tick() }
    func refreshLogin() { login = SMAppService.mainApp.status }

    func refreshNetworks() {
        guard !loadingNetworks else { return }
        loadingNetworks = true
        Task {
            let result = await Task.detached(priority: .utility) { WiFi.savedNetworks() }.value
            var names = result.names
            // Keep an existing choice available across Wi-Fi power changes and upgrades.
            if !ssid.isEmpty && !names.contains(ssid) { names.append(ssid) }
            savedNetworks = names.sorted { $0.localizedStandardCompare($1) == .orderedAscending }
            networksMessage = result.message
            loadingNetworks = false
        }
    }

    func setLogin(_ enabled: Bool) {
        do {
            if enabled { try SMAppService.mainApp.register() }
            else { try SMAppService.mainApp.unregister() }
            loginMessage = ""
        } catch { loginMessage = error.localizedDescription }
        refreshLogin()
    }

    private func tick() {
        guard !asleep, let network else { return }
        if case .grace(let deadline) = incident.phase {
            let seconds = max(0, Int(ceil(deadline - now)))
            if remaining != seconds { remaining = seconds }
        } else if remaining != nil { remaining = nil }
        guard !busy, now >= next else { return }
        let version = revision
        let started = now
        busy = true
        Task {
            let result: Reading
            if network == .unsatisfied {
                result = Reading(state: .offline, source: "No network connection")
            } else { result = await EgressProbe().check() }
            busy = false
            guard version == revision, !asleep else { tick(); return }
            accept(result, started: started)
        }
    }

    private func accept(_ result: Reading, started: Double) {
        let previous = reading.state
        reading = result
        if previous != result.state { WidgetCenter.shared.reloadTimelines(ofKind: "EgressWatchStatus") }
        let wasActive = incident.phase != .idle
        let action = incident.observe(result.state, started: started, now: now, automatic: automatic)
        if wasActive && incident.phase == .idle {
            remaining = nil
            activity = result.state == .us ? "US exit restored." : "Exit location is unknown. Automatic quit canceled for this incident."
        }
        switch incident.phase {
        case .grace(let deadline):
            remaining = max(0, Int(ceil(deadline - now)))
            next = min(now + 3, deadline)
        case .reconnecting, .verifying: next = now + 3
        case .handled: next = now + 10
        case .idle: next = now + (result.state == .us ? 60 : 10)
        }
        switch action {
        case .alertAndReconnect:
            activity = "Reconnecting to Wi-Fi…"
            onIncident?()
            let token = incident.generation
            let name = ssid
            Task {
                let message = await Task.detached { WiFi.reconnect(preferred: name) }.value
                guard incident.generation == token else { return }
                activity = message
                incident.wifiFinished(generation: token)
                invalidate()
            }
        case .stopClaude:
            remaining = nil
            stopClaude()
        case .none: break
        }
    }

    func stopClaude() {
        guard !stopping else { return }
        stopping = true
        Task {
            activity = await ClaudeProcesses.stop()
            stopping = false
        }
    }
}
