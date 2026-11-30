import Foundation

struct ClashStatus: Codable, Equatable {
    enum State: String, Codable {
        case healthy, notRunning, tunOff, unavailable
    }

    let state: State
    let checkedAt: Date

    var requiresClaudeQuit: Bool { state == .notRunning || state == .tunOff }
}
