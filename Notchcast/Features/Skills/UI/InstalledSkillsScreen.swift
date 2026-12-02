import SwiftUI

/// Manage Skills: every global skill across agents, split by whether the Skills CLI manages it.
struct InstalledSkillsScreen: PaletteScreen {
    let coordinator: SkillsCoordinator
    let vm: PaletteState
    let metrics: InterfaceMetrics
    let openActions: () -> Void

    private var library: SkillLibrary { coordinator.library }

    private var filtered: [InstalledSkill] {
        let query = vm.query.trimmingCharacters(in: .whitespaces).lowercased()
        guard !query.isEmpty else { return library.visibleSkills }
        return library.visibleSkills.filter { skill in
            ([skill.name, skill.displaySource ?? "", skill.description ?? ""] + skill.agents)
                .contains { $0.lowercased().contains(query) }
        }
    }

    /// Managed first, then the rest, which is the order the sections draw.
    var rows: [InstalledSkill] {
        let skills = filtered
        return skills.filter(\.managedBySkillsCLI) + skills.filter { !$0.managedBySkillsCLI }
    }

    var primaryActionTitle: String { String(localized: "Show in Finder") }

    private func skill(at selection: Int) -> InstalledSkill? {
        let rows = rows
        return rows.indices.contains(selection) ? rows[selection] : nil
    }

    func hasActions(at selection: Int) -> Bool { skill(at: selection) != nil }

    func activate(at selection: Int) {
        guard let skill = skill(at: selection) else { return }
        coordinator.showInFinder(skill.path)
    }

    func secondary(at selection: Int) -> Bool {
        guard let skill = skill(at: selection) else { return false }
        coordinator.openInEditor(skill)
        return true
    }

    func perform(_ shortcut: PaletteShortcut, at selection: Int) -> Bool {
        if shortcut == .restart {
            library.refresh(checkingUpdates: true)
            return true
        }
        guard let skill = skill(at: selection) else { return false }
        switch shortcut {
        case .showInFinder: coordinator.showInFinder(skill.path)
        case .copyFile: coordinator.copyContents(of: skill)
        case .copyName: coordinator.copy(skill.name, confirmation: String(localized: "Copied skill name"))
        case .copyPath: coordinator.copy(skill.path, confirmation: String(localized: "Copied install path"))
        case .openInApp:
            guard let page = skill.registrySkill?.pageURL else { return false }
            coordinator.open(page)
        case .delete:
            guard Self.canRemove(skill) else { return false }
            Task { await coordinator.remove(skill) }
        default: return false
        }
        return true
    }

    static func canRemove(_ skill: InstalledSkill) -> Bool {
        skill.managedBySkillsCLI ? !skill.removableAgents.isEmpty : !skill.locations.isEmpty
    }

    func actions(at selection: Int) -> PopoverMenuContent? {
        guard let skill = skill(at: selection) else { return nil }
        var items = [
            PopoverMenuItem(title: String(localized: "Show in Finder"), systemImage: "folder", shortcut: "↵") {
                coordinator.showInFinder(skill.path)
            },
            PopoverMenuItem(title: String(localized: "Open in Editor"), systemImage: "pencil", shortcut: "⌘↵") {
                coordinator.openInEditor(skill)
            }
        ]
        if let registry = skill.registrySkill {
            items.append(
                PopoverMenuItem(title: String(localized: "Open on skills.sh"), systemImage: "globe", shortcut: "⌘O") {
                    coordinator.open(registry.pageURL)
                })
        }
        if let repository = skill.repositoryURL {
            items.append(
                PopoverMenuItem(
                    title: String(localized: "Open Repository"), systemImage: "chevron.left.forwardslash.chevron.right"
                ) { coordinator.open(repository) })
        }
        if let registry = skill.registrySkill {
            items += SkillsActions.audits(library.audits[registry.id], coordinator: coordinator)
        }
        items += [
            PopoverMenuItem(
                title: String(localized: "Copy Skill Contents"), systemImage: "doc.on.doc", startsSection: true,
                shortcut: "⇧⌘C"
            ) { coordinator.copyContents(of: skill) },
            PopoverMenuItem(title: String(localized: "Copy Skill Name"), systemImage: "textformat", shortcut: "⌥⌘C") {
                coordinator.copy(skill.name, confirmation: String(localized: "Copied skill name"))
            },
            PopoverMenuItem(title: String(localized: "Copy Install Path"), systemImage: "folder", shortcut: "⌃⌘C") {
                coordinator.copy(skill.path, confirmation: String(localized: "Copied install path"))
            }
        ]
        if let repository = skill.repositoryURL {
            items.append(
                PopoverMenuItem(title: String(localized: "Copy Source URL"), systemImage: "link") {
                    coordinator.copy(repository.absoluteString, confirmation: String(localized: "Copied source URL"))
                })
        }
        if Self.canRemove(skill) {
            items.append(
                PopoverMenuItem(
                    title: skill.managedBySkillsCLI
                        ? String(localized: "Remove Skill") : String(localized: "Move to Trash"),
                    systemImage: "trash", startsSection: true, shortcut: "⌃X", isDestructive: true
                ) { Task { await coordinator.remove(skill) } })
        }
        items.append(
            PopoverMenuItem(
                title: String(localized: "Refresh Installed Skills"), systemImage: "arrow.clockwise",
                startsSection: true, shortcut: "⌘R"
            ) { library.refresh(checkingUpdates: true) })
        items += SkillsActions.agentFilter(library: library)
        return PopoverMenuContent(header: skill.name, items: items)
    }

    func body(selection: Int, scroll: ScrollIntent) -> AnyView {
        let rows = rows
        guard !rows.isEmpty else {
            if library.isScanning && !library.hasScanned {
                return AnyView(EmptyResults(text: String(localized: "Looking for installed skills…")))
            }
            if library.skills.isEmpty {
                return AnyView(
                    EmptyResults(
                        text: String(localized: "No installed skills"),
                        detail: String(localized: "No skills are installed globally for any supported agent."),
                        systemImage: "hammer"))
            }
            return AnyView(EmptyResults(text: String(localized: "No matching skills")))
        }
        let selected = skill(at: selection)
        let item = { (skill: InstalledSkill) in
            SkillsListItem(
                id: skill.id, tint: skill.managedBySkillsCLI ? .orange : .brown, title: skill.name,
                subtitle: skill.displaySource, trailing: String(skill.agents.count), trailingSymbol: "cpu",
                badge: skill.hasUpdate ? .update : nil)
        }
        let managed = rows.filter(\.managedBySkillsCLI).map(item)
        let local = rows.filter { !$0.managedBySkillsCLI }.map(item)
        let updates = rows.filter(\.hasUpdate).count
        let managedTitle =
            updates > 0
            ? String(localized: "Skills CLI Managed · \(updates) updates available")
            : String(localized: "Skills CLI Managed")
        return AnyView(
            HStack(spacing: 0) {
                SkillsList(
                    sections: [(managedTitle, managed), (String(localized: "Local or Externally Managed"), local)],
                    selectedID: selected?.id, scroll: scroll,
                    onSelect: { id in vm.selection = rows.firstIndex { $0.id == id } ?? 0 },
                    onActivate: { id in
                        if let skill = rows.first(where: { $0.id == id }) { coordinator.showInFinder(skill.path) }
                    },
                    onActions: { id in
                        vm.selection = rows.firstIndex { $0.id == id } ?? 0
                        openActions()
                    }
                )
                .frame(width: metrics.size.clipboardListWidth)
                Rectangle().fill(Theme.Colors.separator).frame(width: Theme.Size.hairline)
                if let selected {
                    InstalledSkillDetail(skill: selected, library: library)
                } else {
                    Color.clear
                }
            })
    }
}

/// The selected skill's SKILL.md, then where it came from and who uses it.
private struct InstalledSkillDetail: View {
    @Environment(\.metrics) private var metrics
    let skill: InstalledSkill
    let library: SkillLibrary

    var body: some View {
        let document = library.documents[skill.skillFile]
        ScrollView {
            VStack(alignment: .leading, spacing: metrics.spacing.lg) {
                if let document {
                    if document.body.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                        Text(verbatim: skill.name).font(.title3.weight(.semibold))
                    } else {
                        SkillMarkdownView(markdown: document.body)
                    }
                } else {
                    Text(verbatim: String(localized: "Loading…")).foregroundStyle(.secondary)
                }
                Rectangle().fill(Theme.Colors.separator).frame(height: Theme.Size.hairline)
                SkillsInfoPanel(groups: groups(document))
            }
            .frame(maxWidth: .infinity, alignment: .topLeading)
            .padding(metrics.spacing.lg)
        }
        .thinScrollbar()
        // Read as the pane first shows a skill, so arrowing through the list stays cheap.
        .task(id: skill.id) {
            library.loadDocument(for: skill)
            if let registry = skill.registrySkill { library.loadAudits(for: registry) }
        }
    }

    private func groups(_ document: SkillDocument?) -> [[SkillsInfoRow]] {
        var status: [SkillsInfoRow] = []
        if skill.hasUpdate {
            status.append(
                SkillsInfoRow(
                    label: String(localized: "Status"), value: String(localized: "Update available"),
                    tone: Theme.Colors.warning))
            status.append(
                SkillsInfoRow(
                    label: String(localized: "Updating"),
                    value: String(
                        localized: """
                            The Skills CLI’s update command can change other agents’ installs, so it isn’t run \
                            from here.
                            """)))
        }
        var metadata: [SkillsInfoRow] = []
        if let description = document?.description ?? skill.description {
            metadata.append(SkillsInfoRow(label: String(localized: "Description"), value: description))
        }
        if let license = document?.license {
            metadata.append(SkillsInfoRow(label: String(localized: "License"), value: license))
        }
        let management: String
        if skill.managedBySkillsCLI {
            management = String(localized: "Skills CLI")
        } else if skill.isRecordedLocal {
            management = String(localized: "Local source (read-only)")
        } else {
            management = String(localized: "Local or externally managed")
        }
        var local = [SkillsInfoRow(label: String(localized: "Management"), value: management)]
        if skill.isRecordedLocal, let source = skill.displaySource {
            local.append(SkillsInfoRow(label: String(localized: "Recorded Source"), value: source))
        }
        if let installed = Self.date(skill.lock?.installedAt) {
            local.append(
                SkillsInfoRow(
                    label: skill.isRecordedLocal ? String(localized: "Recorded Installed") : String(localized: "Installed"),
                    value: installed))
        }
        if let updated = Self.date(skill.lock?.updatedAt) {
            local.append(
                SkillsInfoRow(
                    label: skill.isRecordedLocal ? String(localized: "Recorded Updated") : String(localized: "Updated"),
                    value: updated))
        }
        local.append(
            SkillsInfoRow(
                label: String(localized: "Agents"),
                value: skill.agents.isEmpty ? String(localized: "Not linked") : skill.agents.formatted(.list(type: .and))))
        local.append(SkillsInfoRow(label: String(localized: "Path"), value: skill.path))
        var links: [SkillsInfoRow] = []
        if let registry = skill.registrySkill {
            links.append(SkillsInfoRow(label: "skills.sh", value: "\(registry.source)/\(registry.name)", url: registry.pageURL))
        }
        if let repository = skill.repositoryURL {
            links.append(
                SkillsInfoRow(
                    label: String(localized: "Repository"), value: skill.displaySource ?? repository.absoluteString,
                    url: repository))
        }
        var audits: [SkillsInfoRow] = []
        if let registry = skill.registrySkill {
            audits = SkillAuditRows.rows(
                library.audits[registry.id], isLoading: library.isLoadingAudits(for: registry),
                note: skill.hasUpdate ? String(localized: "Results apply to the latest version available via update.") : nil)
        }
        return [status, metadata, local, links, audits]
    }

    private static func date(_ iso: String?) -> String? {
        guard let iso else { return nil }
        let parsed =
            (try? Date.ISO8601FormatStyle(includingFractionalSeconds: true).parse(iso))
            ?? (try? Date.ISO8601FormatStyle().parse(iso))
        return parsed?.formatted(date: .abbreviated, time: .omitted)
    }
}
