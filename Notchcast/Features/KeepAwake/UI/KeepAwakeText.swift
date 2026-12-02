import Foundation

/// Keep Awake's sentences and the lengths and moments inside them, in the reader's locale.
enum KeepAwakeText {
    /// "1h 30m", "45s": two units at most, so a long session never reads like a stopwatch.
    static func duration(_ seconds: Int) -> String {
        let formatter = DateComponentsFormatter()
        formatter.unitsStyle = .abbreviated
        formatter.allowedUnits = seconds < 60 ? [.second] : [.day, .hour, .minute]
        formatter.maximumUnitCount = 2
        formatter.zeroFormattingBehavior = .dropAll
        return formatter.string(from: TimeInterval(seconds)) ?? "\(seconds)s"
    }

    /// The time alone today, the weekday with it on another day.
    static func moment(_ date: Date, now: Date, calendar: Calendar = .current) -> String {
        if calendar.isDate(date, inSameDayAs: now) {
            return date.formatted(date: .omitted, time: .shortened)
        }
        return date.formatted(.dateTime.weekday(.abbreviated).hour().minute())
    }

    static func timeOfDay(_ time: KeepAwakeTimeOfDay, calendar: Calendar = .current) -> String {
        let date =
            calendar.date(bySettingHour: time.hour, minute: time.minute, second: 0, of: Date()) ?? Date()
        return date.formatted(date: .omitted, time: .shortened)
    }

    static func weekdayName(_ weekday: Int, calendar: Calendar = .current) -> String {
        let names = calendar.standaloneWeekdaySymbols
        return names.indices.contains(weekday - 1) ? names[weekday - 1] : ""
    }

    /// The menu bar's status line and the status command's report.
    static func status(of session: KeepAwakeSession?, now: Date) -> String {
        guard let session else { return String(localized: "Your Mac isn't caffeinated") }
        switch session.reason {
        case .indefinite:
            return String(localized: "Your Mac is caffeinated until you decaffeinate it")
        case .duration:
            let left = duration(session.remainingSeconds(at: now) ?? 0)
            return String(localized: "Your Mac is caffeinated for another \(left)")
        case .until:
            let end = moment(session.ends ?? now, now: now)
            return String(localized: "Your Mac is caffeinated until \(end)")
        case .app(let name, _):
            return String(localized: "Your Mac is caffeinated while \(name) is running")
        case .schedule:
            let end = moment(session.ends ?? now, now: now)
            return String(localized: "Your Mac is caffeinated by its schedule until \(end)")
        }
    }

    /// "Mon–Fri" style summary of a request's days, for the row that saves it.
    static func days(_ weekdays: [Int], calendar: Calendar = .current) -> String {
        let all = Array(KeepAwakeSchedule.weekdays)
        if weekdays == all { return String(localized: "Every day") }
        if weekdays == [2, 3, 4, 5, 6] { return String(localized: "Weekdays") }
        if weekdays == [1, 7] { return String(localized: "Weekends") }
        if weekdays.count == 1, let day = weekdays.first { return weekdayName(day, calendar: calendar) }
        let ordered = KeepAwakeSchedule.weekdays.map { ($0 - calendar.firstWeekday + 7) % 7 }
        let sorted = weekdays.sorted { ordered[$0 - 1] < ordered[$1 - 1] }
        let names = calendar.shortStandaloneWeekdaySymbols
        return sorted.compactMap { names.indices.contains($0 - 1) ? names[$0 - 1] : nil }
            .formatted(.list(type: .and, width: .narrow))
    }
}
