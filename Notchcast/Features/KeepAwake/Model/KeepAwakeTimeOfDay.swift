import Foundation

/// A wall-clock time with no date: "5pm", "17:30", "5:30 pm", "0930", "noon".
struct KeepAwakeTimeOfDay: Hashable, Comparable, Codable, Sendable {
    /// Minutes since midnight, `0..<1440`.
    let minutes: Int

    init?(hour: Int, minute: Int) {
        guard (0...23).contains(hour), (0...59).contains(minute) else { return nil }
        minutes = hour * 60 + minute
    }

    init(from decoder: any Decoder) throws {
        let value = try decoder.singleValueContainer().decode(Int.self)
        guard (0..<1440).contains(value) else {
            throw DecodingError.dataCorrupted(
                .init(codingPath: decoder.codingPath, debugDescription: "Minute \(value) is out of range"))
        }
        minutes = value
    }

    func encode(to encoder: any Encoder) throws {
        var container = encoder.singleValueContainer()
        try container.encode(minutes)
    }

    var hour: Int { minutes / 60 }
    var minute: Int { minutes % 60 }

    static func < (lhs: Self, rhs: Self) -> Bool { lhs.minutes < rhs.minutes }

    /// What was typed: `isExplicit` is false for "5" or "5:30", which could be morning or evening.
    struct Reading: Equatable, Sendable {
        let time: KeepAwakeTimeOfDay
        let isExplicit: Bool
    }

    static func read(_ text: String) -> Reading? {
        var rest = text.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        switch rest {
        case "noon", "midday":
            return KeepAwakeTimeOfDay(hour: 12, minute: 0).map { Reading(time: $0, isExplicit: true) }
        case "midnight":
            return KeepAwakeTimeOfDay(hour: 0, minute: 0).map { Reading(time: $0, isExplicit: true) }
        default: break
        }
        let meridiem = Self.meridiem(stripping: &rest)
        let digits = rest.trimmingCharacters(in: .whitespaces)
        guard let (hour, minute, leadingZero) = Self.clock(digits) else { return nil }
        if let isPM = meridiem {
            guard (1...12).contains(hour) else { return nil }
            let converted = hour % 12 + (isPM ? 12 : 0)
            return KeepAwakeTimeOfDay(hour: converted, minute: minute).map {
                Reading(time: $0, isExplicit: true)
            }
        }
        // 24 reads as midnight; past 12 or zero-padded reads as a 24-hour clock.
        let hour24 = hour == 24 && minute == 0 ? 0 : hour
        let explicit = hour == 0 || hour > 12 || leadingZero
        return KeepAwakeTimeOfDay(hour: hour24, minute: minute).map {
            Reading(time: $0, isExplicit: explicit)
        }
    }

    /// "am"/"pm" with or without dots, also a lone "a"/"p" after the digits.
    private static func meridiem(stripping text: inout String) -> Bool? {
        let suffixes: [(String, Bool)] = [
            ("a.m.", false), ("p.m.", true), ("am", false), ("pm", true), ("a", false), ("p", true)
        ]
        for (suffix, isPM) in suffixes where text.hasSuffix(suffix) {
            let head = text.dropLast(suffix.count)
            guard let last = head.last(where: { $0 != " " }), last.isNumber else { continue }
            text = String(head)
            return isPM
        }
        return nil
    }

    /// `H`, `HH`, `H:MM`, `H.MM` or `HHMM`.
    private static func clock(_ text: String) -> (hour: Int, minute: Int, leadingZero: Bool)? {
        guard !text.isEmpty, text.allSatisfy({ $0.isASCII && ($0.isNumber || $0 == ":" || $0 == ".") })
        else { return nil }
        let parts = text.split(separator: text.contains(":") ? ":" : ".", omittingEmptySubsequences: false)
        let leadingZero = text.count > 1 && text.hasPrefix("0")
        switch parts.count {
        case 1:
            let digits = parts[0]
            if digits.count <= 2, let hour = Int(digits) { return (hour, 0, leadingZero) }
            guard digits.count == 4, let hour = Int(digits.prefix(2)), let minute = Int(digits.suffix(2))
            else { return nil }
            return (hour, minute, true)
        case 2:
            guard (1...2).contains(parts[0].count), parts[1].count == 2, let hour = Int(parts[0]),
                let minute = Int(parts[1])
            else { return nil }
            return (hour, minute, leadingZero)
        default:
            return nil
        }
    }

    /// The first moment after `now` that the typed time names; an ambiguous one takes the nearer half.
    static func nextOccurrence(of text: String, after now: Date, calendar: Calendar) -> Date? {
        guard let reading = read(text) else { return nil }
        let candidates =
            reading.isExplicit
            ? [reading.time]
            : [
                reading.time,
                KeepAwakeTimeOfDay(hour: (reading.time.hour + 12) % 24, minute: reading.time.minute)
            ]
            .compactMap { $0 }
        return candidates.compactMap { $0.nextDate(after: now, calendar: calendar) }.min()
    }

    func nextDate(after now: Date, calendar: Calendar) -> Date? {
        calendar.nextDate(
            after: now, matching: DateComponents(hour: hour, minute: minute, second: 0),
            matchingPolicy: .nextTime)
    }

    /// Today's instance of this time, or the next valid one when a DST change skips it.
    func date(onDayOf day: Date, calendar: Calendar) -> Date? {
        let start = calendar.startOfDay(for: day)
        return calendar.date(bySettingHour: hour, minute: minute, second: 0, of: start)
    }
}
