import Foundation

/// A typed schedule: "Weekdays from 09:00 to 17:00", "Mon-Fri 9am-5pm",
/// "every day except Saturday and Sunday from 9:00 to 17:30".
struct KeepAwakeScheduleRequest: Equatable, Sendable {
    /// `Calendar` weekdays, ascending.
    let weekdays: [Int]
    let start: KeepAwakeTimeOfDay
    let end: KeepAwakeTimeOfDay

    enum Problem: Error, Equatable, Sendable {
        case missingTimes
        case unknownWord(String)
        case nothingLeftAfterExcept
        case endNotAfterStart
    }

    var schedules: [KeepAwakeSchedule] {
        weekdays.compactMap { KeepAwakeSchedule(weekday: $0, start: start, end: end) }
    }

    /// `dayNames[0]` names Sunday; each entry lists every spelling of that day, lowercased.
    static func parse(_ text: String, dayNames: [[String]] = englishDayNames) -> Result<Self, Problem> {
        let tokens = tokenize(text)
        var times: [KeepAwakeTimeOfDay.Reading] = []
        var included: Set<Int> = []
        var excluded: Set<Int> = []
        var excepting = false
        var index = 0
        while index < tokens.count {
            let token = tokens[index]
            defer { index += 1 }
            if let days = group(token, next: tokens[ifPresent: index + 1]) {
                if token == "every" { index += 1 }
                excepting ? excluded.formUnion(days) : included.formUnion(days)
                continue
            }
            if fillers.contains(token) || rangeWords.contains(token) { continue }
            if token == "except" || token == "but" || token == "excluding" {
                excepting = true
                continue
            }
            if let day = weekday(token, dayNames: dayNames) {
                var days: Set<Int> = [day]
                if let range = tokens[ifPresent: index + 1], rangeWords.contains(range),
                    let last = tokens[ifPresent: index + 2].flatMap({ weekday($0, dayNames: dayNames) })
                {
                    days = span(from: day, to: last)
                    index += 2
                }
                excepting ? excluded.formUnion(days) : included.formUnion(days)
                continue
            }
            if let reading = time(token, meridiem: tokens[ifPresent: index + 1]) {
                if let next = tokens[ifPresent: index + 1], meridiems.contains(next) { index += 1 }
                times.append(reading)
                continue
            }
            return .failure(.unknownWord(token))
        }
        guard times.count == 2 else { return .failure(.missingTimes) }
        let start = times[0].time
        var end = times[1].time
        // "9 to 5" means an afternoon end, so an unmarked hour that would end too early moves on 12.
        if end <= start, !times[1].isExplicit,
            let afternoon = KeepAwakeTimeOfDay(hour: end.hour + 12, minute: end.minute), afternoon > start
        {
            end = afternoon
        }
        guard start < end else { return .failure(.endNotAfterStart) }
        let days = (included.isEmpty ? Set(KeepAwakeSchedule.weekdays) : included).subtracting(excluded)
        guard !days.isEmpty else { return .failure(.nothingLeftAfterExcept) }
        return .success(Self(weekdays: days.sorted(), start: start, end: end))
    }

    static let englishDayNames: [[String]] = [
        ["sunday", "sun", "sundays"], ["monday", "mon", "mondays"],
        ["tuesday", "tue", "tues", "tuesdays"], ["wednesday", "wed", "wednesdays"],
        ["thursday", "thu", "thur", "thurs", "thursdays"], ["friday", "fri", "fridays"],
        ["saturday", "sat", "saturdays"]
    ]

    private static let fillers: Set<String> = ["from", "on", "and", "at", "between", "every", "&"]
    private static let rangeWords: Set<String> = ["-", "to", "through", "thru", "until", "till"]
    private static let meridiems: Set<String> = ["am", "pm", "a.m.", "p.m."]

    /// Splits on spaces and commas, and around dashes, so "mon-fri" and "9-17" become three tokens.
    private static func tokenize(_ text: String) -> [String] {
        var spaced = text.lowercased()
        for dash in ["–", "—", "-"] { spaced = spaced.replacingOccurrences(of: dash, with: " - ") }
        return
            spaced
            .split { $0 == " " || $0 == "," || $0.isNewline || $0 == "\t" }
            .map(String.init)
    }

    private static func group(_ token: String, next: String?) -> Set<Int>? {
        switch token {
        case "daily", "everyday": return Set(KeepAwakeSchedule.weekdays)
        case "every" where next == "day": return Set(KeepAwakeSchedule.weekdays)
        case "weekdays", "weekday", "workdays": return [2, 3, 4, 5, 6]
        case "weekends", "weekend": return [1, 7]
        default: return nil
        }
    }

    private static func weekday(_ token: String, dayNames: [[String]]) -> Int? {
        let word = token.hasSuffix(".") ? String(token.dropLast()) : token
        return dayNames.firstIndex { $0.contains(word) }.map { $0 + 1 }
    }

    /// Inclusive and wrapping, so "Fri-Mon" is the long weekend.
    private static func span(from first: Int, to last: Int) -> Set<Int> {
        var days: Set<Int> = [first]
        var day = first
        while day != last {
            day = day % 7 + 1
            days.insert(day)
        }
        return days
    }

    /// A bare hour counts too ("9-17"), since nothing else in a schedule is a number.
    private static func time(_ token: String, meridiem: String?) -> KeepAwakeTimeOfDay.Reading? {
        if let meridiem, meridiems.contains(meridiem) { return KeepAwakeTimeOfDay.read(token + meridiem) }
        return KeepAwakeTimeOfDay.read(token)
    }
}

extension Array {
    fileprivate subscript(ifPresent index: Int) -> Element? {
        indices.contains(index) ? self[index] : nil
    }
}
