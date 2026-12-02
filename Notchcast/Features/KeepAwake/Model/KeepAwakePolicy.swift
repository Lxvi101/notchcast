import Foundation

/// Decides which session holds the Mac awake, when to look again, and what a stop may do.
enum KeepAwakePolicy {
    struct Window: Equatable, Sendable {
        let weekday: Int
        let start: Date
        let end: Date
    }

    struct Resolution: Equatable, Sendable {
        /// The user's own session, nil once it has run out.
        let manual: KeepAwakeSession?
        /// What holds the assertions: the user's session wins over a schedule's window.
        let active: KeepAwakeSession?
        /// The one moment anything can next change by the clock alone; nil needs no timer.
        let wake: Date?
    }

    static func resolve(
        manual: KeepAwakeSession?, schedules: [KeepAwakeSchedule], now: Date, calendar: Calendar
    ) -> Resolution {
        let manual = manual.flatMap { $0.isLive(at: now) ? $0 : nil }
        let scheduled = window(schedules: schedules, at: now, calendar: calendar).map {
            KeepAwakeSession(reason: .schedule(weekday: $0.weekday), started: $0.start, ends: $0.end)
        }
        let wake = [manual?.ends, nextBoundary(schedules: schedules, after: now, calendar: calendar)]
            .compactMap { $0 }.min()
        return Resolution(manual: manual, active: manual ?? scheduled, wake: wake)
    }

    /// Today's unpaused window, when `now` falls inside it.
    static func window(schedules: [KeepAwakeSchedule], at now: Date, calendar: Calendar) -> Window? {
        let weekday = calendar.component(.weekday, from: now)
        guard let schedule = schedules.first(where: { $0.weekday == weekday && !$0.isPaused }),
            let start = schedule.start.date(onDayOf: now, calendar: calendar),
            let end = schedule.end.date(onDayOf: now, calendar: calendar),
            start <= now, now < end
        else { return nil }
        return Window(weekday: weekday, start: start, end: end)
    }

    /// The next start or end of any unpaused window, at most a week and a day out.
    static func nextBoundary(schedules: [KeepAwakeSchedule], after now: Date, calendar: Calendar) -> Date? {
        let active = schedules.filter { !$0.isPaused }
        guard !active.isEmpty else { return nil }
        let today = calendar.startOfDay(for: now)
        var best: Date?
        for offset in 0...7 {
            guard let day = calendar.date(byAdding: .day, value: offset, to: today) else { continue }
            let weekday = calendar.component(.weekday, from: day)
            for schedule in active where schedule.weekday == weekday {
                for time in [schedule.start, schedule.end] {
                    guard let date = time.date(onDayOf: day, calendar: calendar), date > now else { continue }
                    if best.map({ date < $0 }) ?? true { best = date }
                }
            }
            if best != nil { return best }
        }
        return best
    }

    enum StopDecision: Equatable, Sendable {
        case stop
        /// A schedule would only take over again, so its day is paused along with the stop.
        case pauseAndStop(weekday: Int)
        /// A schedule keeps the Mac awake until `until`, and the user asked to be told first.
        case refuse(until: Date)
    }

    static func stopDecision(
        schedules: [KeepAwakeSchedule], now: Date, calendar: Calendar, pausesSchedules: Bool
    ) -> StopDecision {
        guard let window = window(schedules: schedules, at: now, calendar: calendar) else { return .stop }
        return pausesSchedules ? .pauseAndStop(weekday: window.weekday) : .refuse(until: window.end)
    }
}
