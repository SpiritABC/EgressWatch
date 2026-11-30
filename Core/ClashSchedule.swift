import Foundation

/// Local checks have their own monotonic clock. A manual check between deadlines
/// leaves the next routine check in place, and an already-due check covers both.
struct ClashSchedule {
    static let defaultMinutes = 1
    private(set) var minutes: Int
    private var lastRoutine: TimeInterval?
    private var manualPending = false

    init(minutes: Int = defaultMinutes) {
        self.minutes = Self.clamp(minutes)
    }

    private static func clamp(_ minutes: Int) -> Int {
        min(max(minutes, PollSchedule.supportedMinutes.lowerBound), PollSchedule.supportedMinutes.upperBound)
    }

    mutating func setMinutes(_ value: Int) { minutes = Self.clamp(value) }
    mutating func requestCheck() { manualPending = true }
    mutating func resetAfterSleep() { lastRoutine = nil }

    mutating func take(at uptime: TimeInterval) -> Bool {
        let due = lastRoutine.map { uptime >= $0 + TimeInterval(minutes * 60) } ?? true
        guard due || manualPending else { return false }
        if due { lastRoutine = uptime }
        manualPending = false
        return true
    }

    func validUntil(_ checkedAt: Date) -> Date {
        let interval = TimeInterval(minutes * 60)
        return checkedAt.addingTimeInterval(interval + min(30, interval / 10))
    }
}
