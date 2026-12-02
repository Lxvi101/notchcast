import SwiftUI

/// Picks the agents a skill installs for: ↵ ticks an agent, the first row (or ⌘↵) installs.
struct SkillInstallScreen: PaletteScreen {
    let coordinator: SkillsCoordinator
    let vm: PaletteState
    let openActions: () -> Void

    enum Row: Identifiable, Equatable {
        case confirm
        case agent(String, detected: Bool)

        var id: String {
            switch self {
            case .confirm: "confirm"
            case .agent(let name, _): "agent-" + name
            }
        }
    }

    private var session: SkillInstallSession { coordinator.install }

    var rows: [Row] {
        guard session.skill != nil else { return [] }
        let query = vm.query.trimmingCharacters(in: .whitespaces).lowercased()
        let matches = { (name: String) in query.isEmpty || name.lowercased().contains(query) }
        let agents = coordinator.installableAgents
        return [.confirm] + agents.detected.filter(matches).map { .agent($0, detected: true) }
            + agents.other.filter(matches).map { .agent($0, detected: false) }
    }

    private var installTitle: String {
        session.isReplacing ? String(localized: "Replace Installed Skill") : String(localized: "Install Skill")
    }

    var primaryActionTitle: String {
        let rows = rows
        let index = min(max(vm.selection, 0), max(rows.count - 1, 0))
        guard rows.indices.contains(index), case .agent(let name, _) = rows[index] else { return installTitle }
        return session.locked.contains(name)
            ? String(localized: "Already Installed")
            : session.selected.contains(name) ? String(localized: "Deselect Agent") : String(localized: "Select Agent")
    }

    func isPrimaryActionEnabled(at selection: Int) -> Bool {
        let rows = rows
        guard rows.indices.contains(selection) else { return false }
        switch rows[selection] {
        case .confirm: return !session.chosenAgents.isEmpty
        case .agent(let name, _): return !session.locked.contains(name)
        }
    }

    func activate(at selection: Int) {
        let rows = rows
        guard rows.indices.contains(selection) else { return }
        switch rows[selection] {
        case .confirm: Task { await coordinator.confirmInstall() }
        case .agent(let name, _): session.toggle(name)
        }
    }

    func secondary(at selection: Int) -> Bool {
        Task { await coordinator.confirmInstall() }
        return true
    }

    func actions(at selection: Int) -> PopoverMenuContent? {
        guard let skill = session.skill else { return nil }
        let detected = coordinator.installableAgents.detected.filter { !session.locked.contains($0) }
        return PopoverMenuContent(
            header: skill.name,
            items: [
                PopoverMenuItem(
                    title: installTitle, systemImage: "arrow.down.circle", isEnabled: !session.chosenAgents.isEmpty,
                    shortcut: "⌘↵", isDestructive: session.isReplacing
                ) { Task { await coordinator.confirmInstall() } },
                PopoverMenuItem(
                    title: String(localized: "Select All Detected Agents"), systemImage: "checklist",
                    isEnabled: !detected.isEmpty, startsSection: true
                ) { session.selected.formUnion(detected) },
                PopoverMenuItem(
                    title: String(localized: "Clear Selection"), systemImage: "xmark.circle",
                    isEnabled: !session.selected.isEmpty
                ) { session.selected = [] }
            ])
    }

    func body(selection: Int, scroll: ScrollIntent) -> AnyView {
        guard let skill = session.skill else { return AnyView(EmptyResults(text: String(localized: "No skill selected"))) }
        let rows = rows
        let selectedID = rows.indices.contains(selection) ? rows[selection].id : nil
        let count = session.chosenAgents.count
        let confirm = SkillsListItem(
            id: Row.confirm.id, symbol: session.isReplacing ? "exclamationmark.triangle.fill" : "arrow.down.circle.fill",
            tint: session.isReplacing ? .red : .orange,
            title: session.isReplacing
                ? String(localized: "Replace “\(skill.name)”") : String(localized: "Install “\(skill.name)”"),
            subtitle: count == 0 ? String(localized: "Select at least one agent") : String(localized: "For \(count) agents"),
            trailing: skill.source)
        let agentItems = { (detected: Bool) in
            rows.compactMap { row -> SkillsListItem? in
                guard case .agent(let name, let isDetected) = row, isDetected == detected else { return nil }
                let locked = session.locked.contains(name)
                let ticked = locked || session.selected.contains(name)
                return SkillsListItem(
                    id: row.id, symbol: ticked ? "checkmark.circle.fill" : "circle", tint: ticked ? .green : .gray,
                    title: name, trailing: locked ? String(localized: "Installed") : nil)
            }
        }
        var sections: [(String, [SkillsListItem])] = [(String(localized: "Install"), [confirm])]
        sections.append((String(localized: "Detected on This Mac"), agentItems(true)))
        sections.append((String(localized: "Other Agents"), agentItems(false)))
        return AnyView(
            VStack(spacing: 0) {
                if session.isReplacing, case .conflict(_, let source) = session.match {
                    let installed = source ?? String(localized: "an unknown source")
                    Text(
                        verbatim: String(
                            localized: "Installed from \(installed); this replaces it with \(skill.source)."))
                        .font(.callout)
                        .foregroundStyle(Theme.Colors.warning)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.horizontal, Theme.Spacing.xl)
                        .padding(.top, Theme.Spacing.sm)
                }
                SkillsList(
                    sections: sections, selectedID: selectedID, scroll: scroll,
                    onSelect: { id in vm.selection = rows.firstIndex { $0.id == id } ?? 0 },
                    onActivate: { id in
                        if let index = rows.firstIndex(where: { $0.id == id }) { activate(at: index) }
                    },
                    onActions: { id in
                        vm.selection = rows.firstIndex { $0.id == id } ?? 0
                        openActions()
                    })
            })
    }
}
