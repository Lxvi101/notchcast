import Foundation

/// Holding the display on stops macOS's own idle screen saver, so a session starts it instead.
enum KeepAwakeScreenSaverPolicy {
    enum Step: Equatable, Sendable {
        case launch
        case wait(TimeInterval)
        /// The screen saver is set to Never: nothing to watch for.
        case off
    }

    /// The shortest re-check, so a just-missed deadline never spins.
    static let minimumWait: TimeInterval = 5

    static func step(idle: TimeInterval, delay: Int?, isLocked: Bool, isRunning: Bool) -> Step {
        guard let delay, delay > 0 else { return .off }
        let full = TimeInterval(delay)
        if isLocked || isRunning { return .wait(full) }
        if idle >= full { return .launch }
        return .wait(max(full - idle, minimumWait))
    }
}
