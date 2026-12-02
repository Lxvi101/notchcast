import SwiftUI

/// Manage Plugins: Claude Code and Codex plugins, each install listed apart.
struct AgentPluginsScreen: PaletteScreen {
    let coordinator: SkillsCoordinator
    let vm: PaletteState
    let metrics: InterfaceMetrics
    let openActions: () -> Void

    private var session: AgentPluginsSession { coordinator.plugins }

    /// Host order, so the flat index matches the sections as drawn.
    var rows: [AgentPlugin] {
        let query = vm.query.trimmingCharacters(in: .whitespaces).lowercased()
        let plugins = session.visiblePlugins.filter { plugin in
            query.isEmpty
                || [plugin.name, plugin.pluginID, plugin.host.title, plugin.marketplace ?? "", plugin.scope ?? "",
                    plugin.projectPath ?? ""].contains { $0.lowercased().contains(query) }
        }
        return AgentPlugin.Host.allCases.flatMap { host in plugins.filter { $0.host == host } }
    }

    var primaryActionTitle: String { String(localized: "Show in Finder") }

    private func plugin(at selection: Int) -> AgentPlugin? {
        let rows = rows
        return rows.indices.contains(selection) ? rows[selection] : nil
    }

    func hasPrimaryAction(at selection: Int) -> Bool { plugin(at: selection)?.path != nil }

    func activate(at selection: Int) {
        guard let path = plugin(at: selection)?.path else { return }
        coordinator.showInFinder(path)
    }

    /// ⌘↵ flips a plugin the host lets Notchcast change; anything else has no second action.
    func secondary(at selection: Int) -> Bool {
        guard let plugin = plugin(at: selection), let enabled = plugin.enabled,
            plugin.command(enabled ? .disable : .enable) != nil
        else { return false }
        Task { await coordinator.setEnabled(plugin, !enabled) }
        return true
    }

    func perform(_ shortcut: PaletteShortcut, at selection: Int) -> Bool {
        if shortcut == .restart {
            session.refresh()
            return true
        }
        guard let plugin = plugin(at: selection) else { return false }
        switch shortcut {
        case .copyName: coordinator.copy(plugin.pluginID, confirmation: String(localized: "Copied plugin ID"))
        case .copyPath:
            guard let path = plugin.path else { return false }
            coordinator.copy(path, confirmation: String(localized: "Copied plugin path"))
        case .showInFinder:
            guard let path = plugin.path else { return false }
            coordinator.showInFinder(path)
        case .delete:
            guard plugin.command(.remove) != nil else { return false }
            Task { await coordinator.removePlugin(plugin) }
        default: return false
        }
        return true
    }

    func actions(at selection: Int) -> PopoverMenuContent? {
        guard let plugin = plugin(at: selection) else {
            return PopoverMenuContent(header: nil, items: [refreshItem] + SkillsActions.hostFilter(session: session))
        }
        var items: [PopoverMenuItem] = []
        if let path = plugin.path {
            items.append(
                PopoverMenuItem(title: String(localized: "Show in Finder"), systemImage: "folder", shortcut: "↵") {
                    coordinator.showInFinder(path)
                })
        }
        items.append(
            PopoverMenuItem(
                title: String(localized: "Copy Plugin ID"), systemImage: "number", startsSection: true, shortcut: "⌥⌘C"
            ) { coordinator.copy(plugin.pluginID, confirmation: String(localized: "Copied plugin ID")) })
        if let path = plugin.path {
            items.append(
                PopoverMenuItem(title: String(localized: "Copy Plugin Path"), systemImage: "folder", shortcut: "⌃⌘C") {
                    coordinator.copy(path, confirmation: String(localized: "Copied plugin path"))
                })
        }
        if let enabled = plugin.enabled, plugin.command(enabled ? .disable : .enable) != nil {
            items.append(
                PopoverMenuItem(
                    title: enabled ? String(localized: "Disable Plugin") : String(localized: "Enable Plugin"),
                    systemImage: enabled ? "pause.circle" : "checkmark.circle", startsSection: true, shortcut: "⌘↵"
                ) { Task { await coordinator.setEnabled(plugin, !enabled) } })
        }
        if plugin.command(.remove) != nil {
            items.append(
                PopoverMenuItem(
                    title: String(localized: "Remove Plugin"), systemImage: "trash",
                    startsSection: plugin.enabled == nil, shortcut: "⌃X", isDestructive: true
                ) { Task { await coordinator.removePlugin(plugin) } })
        }
        items.append(refreshItem)
        items += SkillsActions.hostFilter(session: session)
        return PopoverMenuContent(header: plugin.name, items: items)
    }

    private var refreshItem: PopoverMenuItem {
        PopoverMenuItem(
            title: String(localized: "Refresh Plugins"), systemImage: "arrow.clockwise", startsSection: true,
            shortcut: "⌘R"
        ) { session.refresh() }
    }

    func hasActions(at selection: Int) -> Bool { true }

    func body(selection: Int, scroll: ScrollIntent) -> AnyView {
        let rows = rows
        let problems = session.listing.problems
            .filter { session.hostFilter == nil || $0.key == session.hostFilter }
            .sorted { $0.key.rawValue < $1.key.rawValue }
        guard !rows.isEmpty else {
            if session.isScanning && !session.hasScanned {
                return AnyView(EmptyResults(text: String(localized: "Reading installed plugins…")))
            }
            let detail = problems.map { "\($0.key.title): \($0.value)" }.joined(separator: "\n")
            return AnyView(
                EmptyResults(
                    text: session.listing.plugins.isEmpty
                        ? String(localized: "No installed plugins found") : String(localized: "No matching plugins"),
                    detail: detail.isEmpty ? nil : detail, systemImage: "shippingbox"))
        }
        let selected = plugin(at: selection)
        let sections = AgentPlugin.Host.allCases.map { host in
            let items = rows.filter { $0.host == host }.map { plugin in
                SkillsListItem(
                    id: plugin.id, symbol: "shippingbox.fill", tint: host == .claudeCode ? .orange : .blue,
                    title: plugin.name,
                    subtitle: plugin.projectPath.map { ($0 as NSString).lastPathComponent } ?? plugin.marketplace,
                    trailing: plugin.version, badge: plugin.enabled == false ? .disabled : nil)
            }
            return (problems.contains { $0.key == host } ? String(localized: "\(host.title) (unavailable)") : host.title, items)
        }
        return AnyView(
            HStack(spacing: 0) {
                SkillsList(
                    sections: sections, selectedID: selected?.id, scroll: scroll,
                    onSelect: { id in vm.selection = rows.firstIndex { $0.id == id } ?? 0 },
                    onActivate: { id in
                        if let path = rows.first(where: { $0.id == id })?.path { coordinator.showInFinder(path) }
                    },
                    onActions: { id in
                        vm.selection = rows.firstIndex { $0.id == id } ?? 0
                        openActions()
                    }
                )
                .frame(width: metrics.size.clipboardListWidth)
                Rectangle().fill(Theme.Colors.separator).frame(width: Theme.Size.hairline)
                ScrollView {
                    VStack(alignment: .leading, spacing: metrics.spacing.lg) {
                        if let selected {
                            Text(verbatim: selected.name).font(.title3.weight(.semibold))
                            if let description = selected.description {
                                Text(verbatim: description).foregroundStyle(.secondary)
                            }
                            SkillsInfoPanel(groups: Self.groups(selected))
                        }
                        ForEach(problems.map(\.key), id: \.self) { host in
                            Label {
                                Text(verbatim: "\(host.title): \(session.listing.problems[host] ?? "")")
                            } icon: {
                                Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(Theme.Colors.warning)
                            }
                            .font(.callout)
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .topLeading)
                    .padding(metrics.spacing.lg)
                }
                .thinScrollbar()
            })
    }

    private static func groups(_ plugin: AgentPlugin) -> [[SkillsInfoRow]] {
        let status: String
        switch plugin.enabled {
        case true?: status = String(localized: "Enabled")
        case false?: status = String(localized: "Disabled")
        case nil: status = String(localized: "Unknown")
        }
        var rows = [
            SkillsInfoRow(label: String(localized: "Host"), value: plugin.host.title),
            SkillsInfoRow(
                label: String(localized: "Status"), value: status,
                tone: plugin.enabled == true ? Theme.Colors.success : plugin.enabled == false ? Theme.Colors.warning : nil),
            SkillsInfoRow(label: String(localized: "ID"), value: plugin.pluginID)
        ]
        if let version = plugin.version { rows.append(SkillsInfoRow(label: String(localized: "Version"), value: version)) }
        if let scope = plugin.scope { rows.append(SkillsInfoRow(label: String(localized: "Scope"), value: scope)) }
        if let project = plugin.projectPath {
            rows.append(SkillsInfoRow(label: String(localized: "Project"), value: project))
        }
        if let marketplace = plugin.marketplace {
            rows.append(SkillsInfoRow(label: String(localized: "Marketplace"), value: marketplace))
        }
        var location: [SkillsInfoRow] = []
        if let path = plugin.path { location.append(SkillsInfoRow(label: String(localized: "Location"), value: path)) }
        if !plugin.isManageableHere {
            location.append(
                SkillsInfoRow(
                    label: String(localized: "Management"),
                    value: String(localized: "Open the owning project to manage project or local plugins.")))
        }
        return [rows, location]
    }
}
