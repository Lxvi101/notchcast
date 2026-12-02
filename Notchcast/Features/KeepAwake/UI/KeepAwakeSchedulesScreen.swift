import SwiftUI

/// Schedule Caffeination: typing a schedule offers to save it; below, one row per scheduled day.
struct KeepAwakeSchedulesScreen: PaletteScreen {
    private enum Target: Equatable {
        case save(KeepAwakeScheduleRequest)
        /// What was typed reads as no schedule; the row says why and does nothing.
        case problem
        case schedule(KeepAwakeSchedule)
    }

    let coordinator: KeepAwakeCoordinator
    let core: AppCore
    let vm: PaletteState
    let rows: [KeepAwakeRow]
    private let sections: [KeepAwakeSection]
    private let targets: [Target]

    init(coordinator: KeepAwakeCoordinator, core: AppCore, vm: PaletteState) {
        self.coordinator = coordinator
        self.core = core
        self.vm = vm
        let typed = vm.query.trimmingCharacters(in: .whitespacesAndNewlines)
        var sections: [KeepAwakeSection] = []
        var targets: [Target] = []
        if !typed.isEmpty {
            let (row, target) = Self.request(typed, existing: coordinator.schedules.schedules)
            sections.append(KeepAwakeSection(title: String(localized: "New Schedule"), rows: [row]))
            targets.append(target)
        }
        let schedules = coordinator.schedules.schedules
        sections.append(
            KeepAwakeSection(
                title: String(localized: "Schedules"),
                rows: schedules.map { Self.row(for: $0, isRunning: coordinator.isRunning($0)) }))
        targets += schedules.map(Target.schedule)
        self.sections = sections
        self.targets = targets
        rows = sections.flatMap(\.rows)
    }

    private static func request(
        _ typed: String, existing: [KeepAwakeSchedule]
    ) -> (KeepAwakeRow, Target) {
        switch KeepAwakeScheduleRequest.parse(typed, dayNames: KeepAwakeScheduleDayNames.all) {
        case .success(let request):
            let window = String(
                localized:
                    "\(KeepAwakeText.timeOfDay(request.start)) to \(KeepAwakeText.timeOfDay(request.end))")
            let replaced = request.weekdays.filter { day in existing.contains { $0.weekday == day } }
            let note =
                replaced.isEmpty
                ? nil : String(localized: "Replaces \(KeepAwakeText.days(replaced))")
            let row = KeepAwakeRow(
                id: "new", title: KeepAwakeText.days(request.weekdays), subtitle: window,
                icon: .symbol(CommandID.scheduleCaffeination.sfSymbol), trailing: note)
            return (row, .save(request))
        case .failure(let problem):
            let row = KeepAwakeRow(
                id: "new", title: Self.message(for: problem),
                subtitle: String(localized: "Like “Weekdays from 9:00 to 17:00”"),
                icon: .symbol("exclamationmark.triangle.fill"))
            return (row, .problem)
        }
    }

    private static func message(for problem: KeepAwakeScheduleRequest.Problem) -> String {
        switch problem {
        case .missingTimes: String(localized: "Type a start and an end time")
        case .unknownWord(let word): String(localized: "“\(word)” isn't a day or a time")
        case .nothingLeftAfterExcept: String(localized: "That leaves no days")
        case .endNotAfterStart: String(localized: "The end has to come after the start")
        }
    }

    private static func row(for schedule: KeepAwakeSchedule, isRunning: Bool) -> KeepAwakeRow {
        let state =
            isRunning
            ? String(localized: "Running")
            : schedule.isPaused ? String(localized: "Paused") : String(localized: "Scheduled")
        let window = String(
            localized:
                "\(KeepAwakeText.timeOfDay(schedule.start)) to \(KeepAwakeText.timeOfDay(schedule.end))")
        return KeepAwakeRow(
            id: "day-\(schedule.weekday)", title: KeepAwakeText.weekdayName(schedule.weekday),
            subtitle: window, icon: .symbol(schedule.isPaused ? "pause.circle.fill" : "calendar"),
            trailing: state)
    }

    private func target(at selection: Int) -> Target? {
        targets.indices.contains(selection) ? targets[selection] : nil
    }

    var primaryActionTitle: String {
        // The pill carries no selection, so the screen applies the clamp the palette applies.
        switch target(at: min(max(vm.selection, 0), max(targets.count - 1, 0))) {
        case .save, .problem, nil: String(localized: "Save Schedule")
        case .schedule(let schedule):
            schedule.isPaused ? String(localized: "Resume Schedule") : String(localized: "Pause Schedule")
        }
    }

    func hasPrimaryAction(at selection: Int) -> Bool { target(at: selection) != .problem }

    func hasActions(at selection: Int) -> Bool {
        if case .schedule = target(at: selection) { return true }
        return false
    }

    func activate(at selection: Int) {
        switch target(at: selection) {
        case .save(let request): coordinator.saveSchedule(request)
        case .schedule(let schedule):
            coordinator.setSchedulePaused(!schedule.isPaused, weekday: schedule.weekday)
        case .problem, nil: break
        }
    }

    func secondary(at selection: Int) -> Bool { false }

    func perform(_ shortcut: PaletteShortcut, at selection: Int) -> Bool {
        guard shortcut == .delete, case .schedule(let schedule) = target(at: selection) else { return false }
        coordinator.deleteSchedule(weekday: schedule.weekday)
        return true
    }

    func actions(at selection: Int) -> PopoverMenuContent? {
        guard case .schedule(let schedule) = target(at: selection) else { return nil }
        let pause =
            schedule.isPaused
            ? PopoverMenuItem(
                title: String(localized: "Resume Schedule"), systemImage: "play.fill", shortcut: "↵"
            ) { coordinator.setSchedulePaused(false, weekday: schedule.weekday) }
            : PopoverMenuItem(
                title: String(localized: "Pause Schedule"), systemImage: "pause.fill", shortcut: "↵"
            ) { coordinator.setSchedulePaused(true, weekday: schedule.weekday) }
        return PopoverMenuContent(
            header: KeepAwakeText.weekdayName(schedule.weekday),
            items: [
                pause,
                PopoverMenuItem(
                    title: String(localized: "Delete Schedule"), systemImage: "trash", startsSection: true,
                    shortcut: "⌃X", isDestructive: true
                ) { coordinator.deleteSchedule(weekday: schedule.weekday) }
            ])
    }

    func body(selection: Int, scroll: ScrollIntent) -> AnyView {
        guard !rows.isEmpty else {
            return AnyView(
                EmptyResults(
                    text: String(localized: "No schedules yet"),
                    detail: String(
                        localized: "Type the days and times, like “Weekdays from 9:00 to 17:00”, then press ↵"
                    ),
                    systemImage: CommandID.scheduleCaffeination.sfSymbol))
        }
        let selectedID = rows.indices.contains(selection) ? rows[selection].id : nil
        return AnyView(
            KeepAwakeList(
                sections: sections, selectedID: selectedID, scroll: scroll, core: core,
                onActivate: { row in
                    guard let index = rows.firstIndex(of: row) else { return }
                    activate(at: index)
                }))
    }
}

/// English spellings plus the Mac's own, so a schedule can be typed in either.
enum KeepAwakeScheduleDayNames {
    static let all: [[String]] = {
        let calendar = Calendar.current
        let localized = [
            calendar.weekdaySymbols, calendar.shortWeekdaySymbols, calendar.standaloneWeekdaySymbols,
            calendar.shortStandaloneWeekdaySymbols
        ]
        return KeepAwakeScheduleRequest.englishDayNames.enumerated().map { index, english in
            let own = localized.compactMap { $0.indices.contains(index) ? $0[index] : nil }
                .map { $0.lowercased().trimmingCharacters(in: CharacterSet(charactersIn: ".")) }
            return Array(Set(english + own))
        }
    }()
}
