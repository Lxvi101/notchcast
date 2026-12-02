import Foundation

/// One weekday's caffeination window; a day holds at most one, as the schedule screen lists them.
struct KeepAwakeSchedule: Codable, Equatable, Sendable, Identifiable {
    /// `Calendar`'s numbering: 1 is Sunday, 7 is Saturday.
    let weekday: Int
    var start: KeepAwakeTimeOfDay
    var end: KeepAwakeTimeOfDay
    /// Stays set until resumed, on every later week too, the way a paused alarm stays off.
    var isPaused: Bool

    var id: Int { weekday }

    static let weekdays = 1...7

    init?(weekday: Int, start: KeepAwakeTimeOfDay, end: KeepAwakeTimeOfDay, isPaused: Bool = false) {
        guard Self.weekdays.contains(weekday), start < end else { return nil }
        self.weekday = weekday
        self.start = start
        self.end = end
        self.isPaused = isPaused
    }

    init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let weekday = try container.decode(Int.self, forKey: .weekday)
        let start = try container.decode(KeepAwakeTimeOfDay.self, forKey: .start)
        let end = try container.decode(KeepAwakeTimeOfDay.self, forKey: .end)
        let isPaused = try container.decodeIfPresent(Bool.self, forKey: .isPaused) ?? false
        guard let schedule = Self(weekday: weekday, start: start, end: end, isPaused: isPaused) else {
            throw DecodingError.dataCorrupted(
                .init(codingPath: decoder.codingPath, debugDescription: "Invalid schedule window"))
        }
        self = schedule
    }

    /// One schedule per weekday, ordered from the locale's first day of the week.
    static func normalized(_ schedules: [KeepAwakeSchedule], firstWeekday: Int) -> [KeepAwakeSchedule] {
        var byDay: [Int: KeepAwakeSchedule] = [:]
        for schedule in schedules { byDay[schedule.weekday] = schedule }
        return byDay.values.sorted {
            ($0.weekday - firstWeekday + 7) % 7 < ($1.weekday - firstWeekday + 7) % 7
        }
    }

    static func decodeList(_ data: Data?) -> [KeepAwakeSchedule] {
        guard let data else { return [] }
        return (try? JSONDecoder().decode([KeepAwakeSchedule].self, from: data)) ?? []
    }
}
