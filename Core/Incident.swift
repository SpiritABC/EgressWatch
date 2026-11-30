import Foundation

/// All times are monotonic seconds. A sample started before the deadline cannot authorize a stop.
struct Incident {
    enum Phase: Equatable { case idle, reconnecting, verifying, grace(Double), handled }
    enum Action: Equatable { case none, alertAndReconnect, stopClaude }
    private(set) var phase = Phase.idle
    private(set) var generation = 0

    mutating func reset() {
        generation += 1
        phase = .idle
    }
    mutating func wifiFinished(generation expected: Int) {
        if expected == generation && phase == .reconnecting { phase = .verifying }
    }
    mutating func observe(_ state: ExitState, started: Double, now: Double, automatic: Bool) -> Action {
        guard state.unsafe else {
            if phase != .idle { reset() }
            return .none
        }
        switch phase {
        case .idle:
            generation += 1
            phase = .reconnecting
            return .alertAndReconnect
        case .verifying:
            phase = automatic ? .grace(now + 10) : .handled
        case .grace(let deadline):
            if !automatic { phase = .handled }
            else if started >= deadline {
                phase = .handled
                return .stopClaude
            }
        case .reconnecting, .handled: break
        }
        return .none
    }
    mutating func cancelAutomatic() {
        if case .grace = phase { phase = .handled }
    }
}
