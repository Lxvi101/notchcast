import Foundation

/// A typed length of time: "90" (minutes), "1h30m", "1h 30m", "45s", "2 hours", "1:30".
struct KeepAwakeDuration: Equatable, Sendable {
    let seconds: Int

    /// A year: past it a typo, not an intent, and far enough from `Int` overflow on any clock.
    static let maximumSeconds = 366 * 86_400

    /// The menu bar's quick choices, in seconds.
    static let presets: [KeepAwakeDuration] = [
        10 * 60, 30 * 60, 3600, 2 * 3600, 4 * 3600, 8 * 3600, 12 * 3600
    ]
    .map { KeepAwakeDuration(checked: $0) }

    init?(seconds: Int) {
        guard seconds > 0, seconds <= Self.maximumSeconds else { return nil }
        self.seconds = seconds
    }

    private init(checked seconds: Int) {
        self.seconds = seconds
    }

    init?(parsing text: String) {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !trimmed.isEmpty else { return nil }
        guard let total = Self.clock(trimmed) ?? Self.units(trimmed) else { return nil }
        guard total.isFinite, total < Double(Self.maximumSeconds) + 1 else { return nil }
        self.init(seconds: Int(total.rounded()))
    }

    var days: Int { seconds / 86_400 }
    var hours: Int { seconds % 86_400 / 3600 }
    var minutes: Int { seconds % 3600 / 60 }
    var remainingSeconds: Int { seconds % 60 }

    /// `h:mm`, the way a stopwatch reads a length.
    private static func clock(_ text: String) -> Double? {
        let parts = text.split(separator: ":", omittingEmptySubsequences: false)
        guard parts.count == 2, let hours = Int(parts[0]), let minutes = Int(parts[1]),
            parts[1].count == 2, hours >= 0, (0..<60).contains(minutes)
        else { return nil }
        return Double(hours * 3600 + minutes * 60)
    }

    private enum Unit: Int, CaseIterable {
        case second = 1
        case minute = 60
        case hour = 3600
        case day = 86_400

        init?(word: String) {
            switch word {
            case "s", "sec", "secs", "second", "seconds": self = .second
            case "m", "min", "mins", "minute", "minutes": self = .minute
            case "h", "hr", "hrs", "hour", "hours": self = .hour
            case "d", "day", "days": self = .day
            default: return nil
            }
        }

        var smaller: Unit? { Unit.allCases.last { $0.rawValue < rawValue } }
    }

    /// Number–unit pairs in any spacing; a bare number alone is minutes, after a unit the next one.
    private static func units(_ text: String) -> Double? {
        var scanner = Substring(text)
        var total = 0.0
        var used: Set<Unit> = []
        var previous: Unit?
        var pairs = 0
        while true {
            scanner = scanner.drop { $0 == " " || $0 == "," }
            if scanner.hasPrefix("and ") { scanner = scanner.dropFirst(4).drop { $0 == " " } }
            guard !scanner.isEmpty else { break }
            let number = scanner.prefix { $0.isASCII && ($0.isNumber || $0 == ".") }
            guard !number.isEmpty, let value = Double(number) else { return nil }
            scanner = scanner.dropFirst(number.count).drop { $0 == " " }
            let word = scanner.prefix { $0.isLetter }
            scanner = scanner.dropFirst(word.count)
            let unit: Unit
            if word.isEmpty {
                guard let implied = pairs == 0 ? .minute : previous?.smaller else { return nil }
                unit = implied
            } else {
                guard let named = Unit(word: String(word)) else { return nil }
                unit = named
            }
            guard used.insert(unit).inserted else { return nil }
            total += value * Double(unit.rawValue)
            previous = unit
            pairs += 1
        }
        return pairs == 0 ? nil : total
    }
}
