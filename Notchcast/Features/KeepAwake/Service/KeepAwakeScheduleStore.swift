import Foundation
import Observation

/// The weekday schedules, kept in `UserDefaults`: user content the palette edits, not a preference.
@MainActor
@Observable
final class KeepAwakeScheduleStore {
    private(set) var schedules: [KeepAwakeSchedule]
    @ObservationIgnored private let defaults: UserDefaults
    @ObservationIgnored private let firstWeekday: Int

    nonisolated static let defaultsKey = "keepAwakeSchedules"

    init(defaults: UserDefaults = .standard, firstWeekday: Int = Calendar.current.firstWeekday) {
        self.defaults = defaults
        self.firstWeekday = firstWeekday
        schedules = KeepAwakeSchedule.normalized(
            KeepAwakeSchedule.decodeList(defaults.data(forKey: Self.defaultsKey)), firstWeekday: firstWeekday)
    }

    /// A day already scheduled is replaced, as typing a new window for it means.
    func set(_ added: [KeepAwakeSchedule]) {
        save(schedules + added)
    }

    func remove(weekday: Int) {
        save(schedules.filter { $0.weekday != weekday })
    }

    func setPaused(_ paused: Bool, weekday: Int) {
        save(
            schedules.map { schedule in
                guard schedule.weekday == weekday else { return schedule }
                var updated = schedule
                updated.isPaused = paused
                return updated
            })
    }

    private func save(_ updated: [KeepAwakeSchedule]) {
        let normalized = KeepAwakeSchedule.normalized(updated, firstWeekday: firstWeekday)
        guard normalized != schedules else { return }
        schedules = normalized
        if normalized.isEmpty {
            defaults.removeObject(forKey: Self.defaultsKey)
        } else if let data = try? JSONEncoder().encode(normalized) {
            defaults.set(data, forKey: Self.defaultsKey)
        }
    }
}
