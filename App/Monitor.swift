import AppKit
import Combine
import Network
import ServiceManagement
import WidgetKit

@MainActor final class Monitor: ObservableObject {
    @Published private(set) var reading = Reading(state: .unknown, source: "Waiting for first check")
    @Published private var checkingIP = false
    @Published private var checkingClash = false
    var busy: Bool { checkingIP || checkingClash }
    var clash: ClashStatus? { reading.clash }
    @Published private(set) var clashPollMinutes: Int
    @Published private(set) var clashActivity = ""
    @Published var protectClash: Bool {
        didSet {
            guard protectClash != oldValue else { return }
            schedule.defaults.set(protectClash, forKey: "protectClash")
            if protectClash {
                clashSchedule.requestCheck()
                tick()
            } else {
                clashActivity = ""
            }
        }
    }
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
    @Published private(set) var pollMinutes: Int
    @Published private(set) var login = SMAppService.mainApp.status
    @Published private(set) var loginMessage = ""
    var onIncident: (() -> Void)?
    var onReadingUpdated: ((Reading) -> Void)?
    var ippureRetryAfter: Date? { schedule.retryAfter }
    private var incident = Incident()
    private let path = NWPathMonitor()
    private var network: NWPath.Status?
    private var revision = 0
    private var next: Double = 0
    private var requests = PollRequests()
    private let probeClash: () async -> ClashStatus
    private let quitClaudeImmediately: @MainActor () -> String?
    private var clashSchedule: ClashSchedule
    private var sleepGeneration = 0
    private var hasIPSample = false
    private let schedule: PollSchedule
    private let detailsCache = IPPureDetailsCache()
    private var timer: Timer?
    private var asleep = false
    private var now: Double { ProcessInfo.processInfo.systemUptime }

    init(defaults: UserDefaults = .standard,
         probeClash: @escaping () async -> ClashStatus = ClashProbe.check,
         quitClaudeImmediately: @escaping @MainActor () -> String? = ClaudeProcesses.forceStopActive) {
        self.probeClash = probeClash
        self.quitClaudeImmediately = quitClaudeImmediately
        let schedule = PollSchedule(defaults: defaults)
        let local = ClashSchedule(minutes: defaults.object(forKey: "clashPollMinutes") as? Int ?? ClashSchedule.defaultMinutes)
        clashSchedule = local
        clashPollMinutes = local.minutes
        protectClash = defaults.object(forKey: "protectClash") as? Bool ?? true
        self.schedule = schedule
        pollMinutes = schedule.minutes
    }

    func setPollMinutes(_ value: Int) {
        schedule.minutes = value
        guard pollMinutes != schedule.minutes else { return }
        pollMinutes = schedule.minutes
        if incident.phase == .idle || incident.phase == .handled {
            scheduleRoutine()
            tick()
        }
    }

    func setClashPollMinutes(_ value: Int) {
        clashSchedule.setMinutes(value)
        guard clashPollMinutes != clashSchedule.minutes else { return }
        clashPollMinutes = clashSchedule.minutes
        schedule.defaults.set(clashPollMinutes, forKey: "clashPollMinutes")
        if let clash {
            reading.clashValidUntil = clashSchedule.validUntil(clash.checkedAt)
            publish()
        }
        tick()
    }

    private func scheduleRoutine() {
        guard let sample = requests.lastRoutine else { next = 0; return }
        next = now + schedule.routineDelay(after: sample, at: .now, networkAvailable: network != .unsatisfied)
    }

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
        tick()
    }
    @objc private func sleeping() {
        asleep = true
        revision += 1
        sleepGeneration += 1
        clashSchedule.resetAfterSleep()
        incident.reset()
        remaining = nil
    }
    @objc private func waking() { asleep = false; invalidate() }

    private func invalidate() { revision += 1; next = 0; tick() }
    func refresh() { refresh(reloadWidget: false) }
    func refresh(reloadWidget: Bool) {
        clashSchedule.requestCheck()
        requests.enqueue(widget: reloadWidget)
        tick()
    }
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

    private func pollClashIfNeeded() {
        guard !checkingClash, clashSchedule.take(at: now) else { return }
        checkingClash = true
        let generation = sleepGeneration
        Task {
            let result = await probeClash()
            checkingClash = false
            guard !asleep, generation == sleepGeneration else { tick(); return }
            if protectClash && result.requiresClaudeQuit {
                if let message = quitClaudeImmediately() { clashActivity = message }
            } else {
                clashActivity = ""
            }
            var updated = reading
            updated.clash = result
            updated.clashValidUntil = clashSchedule.validUntil(result.checkedAt)
            reading = updated
            publish()
            tick()
        }
    }

    private func publish() {
        guard hasIPSample else { return }
        onReadingUpdated?(reading)
        WidgetCenter.shared.reloadTimelines(ofKind: "EgressWatchStatus")
    }

    private func tick() {
        guard !asleep else { return }
        pollClashIfNeeded()
        if case .grace(let deadline) = incident.phase {
            let seconds = max(0, Int(ceil(deadline - now)))
            if remaining != seconds { remaining = seconds }
        } else if remaining != nil { remaining = nil }
        guard !checkingIP, network != nil, let request = requests.take(scheduledDue: now >= next) else { return }
        let version = revision
        let started = now
        let routine = incident.phase == .idle || incident.phase == .handled
        checkingIP = true
        Task {
            let result: Reading
            if request == .scheduled && network == .unsatisfied {
                result = Reading(state: .offline, source: "No network connection")
            } else {
                let usePrimary = schedule.usesPrimary(for: request, routine: routine, at: .now)
                result = await EgressProbe().check(usingPrimary: usePrimary) { until in
                    self.schedule.rateLimited(until: until, at: .now)
                }
            }
            checkingIP = false
            guard version == revision, !asleep else {
                requests.retry(request)
                tick()
                return
            }
            requests.finish(request, routine: routine, at: result.date)
            accept(result, started: started)
            tick()
        }
    }

    private func accept(_ result: Reading, started: Double) {
        var updated = detailsCache.applying(to: result, at: .now)
        updated.clash = reading.clash
        updated.clashValidUntil = reading.clashValidUntil
        reading = updated
        hasIPSample = true
        publish()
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
        case .handled, .idle: scheduleRoutine()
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
