import SwiftUI

/// Search Skills: the skills.sh registry as you type, marked where a skill is already installed.
struct SkillSearchScreen: PaletteScreen {
    let coordinator: SkillsCoordinator
    let vm: PaletteState
    let openActions: () -> Void

    private var session: SkillSearchSession { coordinator.search }

    var rows: [RegistrySkill] {
        let query = vm.query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard query.count >= SkillRegistry.minimumQueryLength else { return [] }
        return session.visibleResults
    }

    var primaryActionTitle: String { String(localized: "View Details") }

    private func skill(at selection: Int) -> RegistrySkill? {
        let rows = rows
        return rows.indices.contains(selection) ? rows[selection] : nil
    }

    func activate(at selection: Int) {
        guard let skill = skill(at: selection) else { return }
        coordinator.openDetail(skill)
    }

    func secondary(at selection: Int) -> Bool {
        guard let skill = skill(at: selection) else { return false }
        coordinator.beginInstall(skill)
        return true
    }

    func perform(_ shortcut: PaletteShortcut, at selection: Int) -> Bool {
        guard let skill = skill(at: selection) else { return false }
        switch shortcut {
        case .copyFile: coordinator.copyContents(of: skill)
        case .openInApp: coordinator.open(skill.pageURL)
        case .showDetails: coordinator.openDetail(skill)
        default: return false
        }
        return true
    }

    func actions(at selection: Int) -> PopoverMenuContent? {
        guard let skill = skill(at: selection) else { return nil }
        let match = coordinator.match(for: skill)
        let items =
            [
                PopoverMenuItem(
                    title: String(localized: "View Details"), systemImage: "sidebar.right", shortcut: "↵"
                ) { coordinator.openDetail(skill) },
                SkillsActions.install(skill, match: match, coordinator: coordinator, shortcut: "⌘↵")
            ] + SkillsActions.registryItems(skill, coordinator: coordinator)
            + SkillsActions.ownerFilter(session: session)
        return PopoverMenuContent(header: skill.name, items: items)
    }

    func body(selection: Int, scroll: ScrollIntent) -> AnyView {
        let query = vm.query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard query.count >= SkillRegistry.minimumQueryLength else {
            return AnyView(
                EmptyResults(
                    text: String(localized: "Search the skills.sh registry"),
                    detail: String(localized: "Type at least two characters."), systemImage: "hammer"))
        }
        let rows = rows
        if rows.isEmpty {
            switch session.phase {
            case .failed(let message):
                return AnyView(
                    EmptyResults(
                        text: String(localized: "The search failed"), detail: message,
                        systemImage: "exclamationmark.triangle"))
            case .loaded where session.query == query:
                return AnyView(
                    EmptyResults(
                        text: String(localized: "No skills match “\(query)”"),
                        detail: String(localized: "Try different keywords.")))
            default:
                return AnyView(Color.clear)
            }
        }
        let selected = skill(at: selection)
        let items = rows.map { skill in
            let badge: SkillsListItem.Badge? =
                switch coordinator.match(for: skill) {
                case .none: nil
                case .exact: .installed
                case .conflict: .conflict
                }
            return SkillsListItem(
                id: skill.id, tint: badge == .installed ? .green : .orange, title: skill.name,
                subtitle: skill.source, trailing: SkillRegistry.formatCount(skill.installs),
                trailingSymbol: "arrow.down.circle", badge: badge)
        }
        let title =
            session.ownerFilter.map { String(localized: "Results from \($0)") } ?? String(localized: "Results")
        return AnyView(
            SkillsList(
                sections: [(title, items)], selectedID: selected?.id, scroll: scroll,
                onSelect: { id in vm.selection = rows.firstIndex { $0.id == id } ?? 0 },
                onActivate: { id in
                    if let skill = rows.first(where: { $0.id == id }) { coordinator.openDetail(skill) }
                },
                onActions: { id in
                    vm.selection = rows.firstIndex { $0.id == id } ?? 0
                    openActions()
                }))
    }
}
