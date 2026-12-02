import SwiftUI

/// Caffeinate For… and Caffeinate Until: the typed length or time leads, quick choices follow.
struct KeepAwakeTimedScreen: PaletteScreen {
    enum Kind {
        case duration
        case time
    }

    private enum Choice: Equatable {
        case duration(KeepAwakeDuration)
        case until(Date)
    }

    let kind: Kind
    let coordinator: KeepAwakeCoordinator
    let core: AppCore
    let rows: [KeepAwakeRow]
    private let sections: [KeepAwakeSection]
    private let choices: [Choice]
    /// Set when something is typed that reads as neither, so the screen says why it lists nothing.
    private let unreadable: String?

    /// How many whole hours ahead Caffeinate Until offers without typing.
    private static let suggestedHours = 8

    init(kind: Kind, coordinator: KeepAwakeCoordinator, core: AppCore, query: String, now: Date) {
        self.kind = kind
        self.coordinator = coordinator
        self.core = core
        let typed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        var sections: [KeepAwakeSection] = []
        var choices: [Choice] = []
        var unreadable: String?
        let typedChoice: Choice? =
            switch kind {
            case .duration: KeepAwakeDuration(parsing: typed).map(Choice.duration)
            case .time:
                KeepAwakeTimeOfDay.nextOccurrence(of: typed, after: now, calendar: .current).map(Choice.until)
            }
        if !typed.isEmpty {
            if let typedChoice {
                sections.append(
                    KeepAwakeSection(
                        title: String(localized: "Caffeinate"),
                        rows: [Self.row(typedChoice, id: "typed", now: now, active: nil)]))
                choices.append(typedChoice)
            } else {
                unreadable = typed
            }
        }
        if unreadable == nil {
            let suggested = Self.suggestions(kind, now: now)
            sections.append(
                KeepAwakeSection(
                    title: String(localized: "Suggestions"),
                    rows: suggested.enumerated().map { index, choice in
                        Self.row(choice, id: "suggestion-\(index)", now: now, active: coordinator.active)
                    }))
            choices += suggested
        }
        self.sections = sections
        self.choices = choices
        self.unreadable = unreadable
        rows = sections.flatMap(\.rows)
    }

    private static func suggestions(_ kind: Kind, now: Date) -> [Choice] {
        switch kind {
        case .duration:
            return KeepAwakeDuration.presets.map(Choice.duration)
        case .time:
            let calendar = Calendar.current
            guard let hour = calendar.dateInterval(of: .hour, for: now)?.start else { return [] }
            return (1...suggestedHours).compactMap { calendar.date(byAdding: .hour, value: $0, to: hour) }
                .map(Choice.until)
        }
    }

    private static func row(
        _ choice: Choice, id: String, now: Date, active: KeepAwakeSession?
    ) -> KeepAwakeRow {
        switch choice {
        case .duration(let duration):
            let end = now.addingTimeInterval(TimeInterval(duration.seconds))
            return KeepAwakeRow(
                id: id, title: KeepAwakeText.duration(duration.seconds),
                subtitle: String(localized: "Until \(KeepAwakeText.moment(end, now: now))"),
                icon: .symbol(CommandID.caffeinateFor.sfSymbol),
                isChecked: active?.reason == .duration(duration))
        case .until(let end):
            let left = KeepAwakeText.duration(Int(end.timeIntervalSince(now).rounded(.up)))
            return KeepAwakeRow(
                id: id, title: KeepAwakeText.moment(end, now: now),
                subtitle: String(localized: "In \(left)"), icon: .symbol(CommandID.caffeinateUntil.sfSymbol))
        }
    }

    var primaryActionTitle: String { String(localized: "Caffeinate") }

    func hasActions(at selection: Int) -> Bool { false }

    func activate(at selection: Int) {
        guard choices.indices.contains(selection) else { return }
        switch choices[selection] {
        case .duration(let duration): coordinator.caffeinate(for: duration)
        case .until(let end): coordinator.caffeinate(until: end)
        }
    }

    func secondary(at selection: Int) -> Bool { false }

    func body(selection: Int, scroll: ScrollIntent) -> AnyView {
        if let unreadable {
            let detail =
                kind == .duration
                ? String(localized: "Try 90, 1h 30m or 45s") : String(localized: "Try 5pm, 17:30 or 5:30 pm")
            let text =
                kind == .duration
                ? String(localized: "“\(unreadable)” isn't a duration")
                : String(localized: "“\(unreadable)” isn't a time")
            return AnyView(
                EmptyResults(text: text, detail: detail, systemImage: CommandID.caffeinate.sfSymbol))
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
