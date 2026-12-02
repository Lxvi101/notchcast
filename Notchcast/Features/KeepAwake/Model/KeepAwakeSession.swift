import Foundation

/// Why the Mac is being kept awake right now, and until when.
struct KeepAwakeSession: Equatable, Sendable {
    enum Reason: Equatable, Sendable {
        case indefinite
        case duration(KeepAwakeDuration)
        case until
        case app(name: String, processID: Int32)
        case schedule(weekday: Int)
    }

    let reason: Reason
    let started: Date
    /// Nil runs until stopped, or until the app quits for `.app`.
    let ends: Date?

    static func indefinite(now: Date) -> Self {
        Self(reason: .indefinite, started: now, ends: nil)
    }

    static func lasting(_ duration: KeepAwakeDuration, now: Date) -> Self {
        Self(
            reason: .duration(duration), started: now,
            ends: now.addingTimeInterval(TimeInterval(duration.seconds)))
    }

    static func until(_ end: Date, now: Date) -> Self? {
        guard end > now else { return nil }
        return Self(reason: .until, started: now, ends: end)
    }

    static func whileRunning(name: String, processID: Int32, now: Date) -> Self {
        Self(reason: .app(name: name, processID: processID), started: now, ends: nil)
    }

    var isScheduled: Bool {
        if case .schedule = reason { return true }
        return false
    }

    func isLive(at now: Date) -> Bool {
        ends.map { $0 > now } ?? true
    }

    /// Whole seconds left, rounded up so the last second still reads as one.
    func remainingSeconds(at now: Date) -> Int? {
        ends.map { max(0, Int($0.timeIntervalSince(now).rounded(.up))) }
    }
}
