import SwiftUI

/// A row of Named Ports: a saved name, or the name the search field spells out, ready to save.
enum NamedPortRow: Hashable, Identifiable {
    /// `replacing` is the name the port has now, when saving would rename it.
    case save(NamedPortDraft, replacing: String?)
    case entry(NamedPort)

    var id: String {
        switch self {
        case .save: "save"
        case .entry(let entry): String(entry.port)
        }
    }
}

/// Named Ports: labels for ports, typed straight into the search field as `3000 Next.js`.
struct NamedPortsScreen: PaletteScreen {
    let coordinator: PortCoordinator
    let settings: AppSettings
    let vm: PaletteState
    let openActions: () -> Void

    var rows: [NamedPortRow] {
        let names = settings.portNames
        guard let draft = NamedPortDraft.parse(vm.query) else {
            return names.matching(vm.query).map(NamedPortRow.entry)
        }
        let current = names[draft.port]
        let save: [NamedPortRow] = current == draft.name ? [] : [.save(draft, replacing: current)]
        return save + names.entries.filter { $0.port == draft.port }.map(NamedPortRow.entry)
    }

    var primaryActionTitle: String {
        switch row(at: vm.selection) {
        case .save: String(localized: "Save Name")
        case .entry, nil: String(localized: "Edit Name")
        }
    }

    private func row(at selection: Int) -> NamedPortRow? {
        let rows = rows
        return rows.indices.contains(selection) ? rows[selection] : nil
    }

    private func entry(at selection: Int) -> NamedPort? {
        guard case .entry(let entry) = row(at: selection) else { return nil }
        return entry
    }

    func hasActions(at selection: Int) -> Bool { entry(at: selection) != nil }

    func activate(at selection: Int) {
        switch row(at: selection) {
        case .save(let draft, _): coordinator.saveName(draft)
        case .entry(let entry): coordinator.editName(entry)
        case nil: break
        }
    }

    func secondary(at selection: Int) -> Bool { false }

    func perform(_ shortcut: PaletteShortcut, at selection: Int) -> Bool {
        if shortcut == .newItem {
            vm.rewriteQuery("")
            return true
        }
        guard let entry = entry(at: selection) else { return false }
        switch shortcut {
        case .edit: coordinator.editName(entry)
        case .delete: Task { await coordinator.deleteName(entry) }
        default: return false
        }
        return true
    }

    func actions(at selection: Int) -> PopoverMenuContent? {
        guard let entry = entry(at: selection) else { return nil }
        return PopoverMenuContent(
            header: entry.name,
            items: [
                PopoverMenuItem(
                    title: String(localized: "Edit Name"), systemImage: "pencil", shortcut: "↵"
                ) {
                    coordinator.editName(entry)
                },
                PopoverMenuItem(
                    title: String(localized: "Delete Name"), systemImage: "trash",
                    startsSection: true, shortcut: "⌃X", isDestructive: true
                ) {
                    Task { await coordinator.deleteName(entry) }
                }
            ])
    }

    func body(selection: Int, scroll: ScrollIntent) -> AnyView {
        let rows = rows
        let selectedID = rows.indices.contains(selection) ? rows[selection].id : nil
        guard !rows.isEmpty else {
            let empty =
                settings.portNames.isEmpty
                ? String(localized: "Type a port and a name, like “3000 Next.js”")
                : String(localized: "No matching named ports")
            return AnyView(EmptyResults(text: empty))
        }
        return AnyView(
            NamedPortsList(
                rows: rows, selectedID: selectedID, scroll: scroll,
                onSelect: { row in
                    if let index = rows.firstIndex(of: row) { vm.selection = index }
                },
                onActivate: { activate(at: vm.selection) },
                onActions: { row in
                    if let index = rows.firstIndex(of: row) { vm.selection = index }
                    openActions()
                }))
    }
}

private struct NamedPortsList: View {
    @Environment(\.metrics) private var metrics
    @Environment(AppCore.self) private var core
    let rows: [NamedPortRow]
    let selectedID: NamedPortRow.ID?
    let scroll: ScrollIntent
    let onSelect: (NamedPortRow) -> Void
    let onActivate: () -> Void
    let onActions: (NamedPortRow) -> Void

    var body: some View {
        PaletteTable(
            items: rows, id: \.id, sizing: { _ in "named-port" }, selectedID: selectedID,
            scroll: scroll, atOrigin: selectedID != nil && selectedID == rows.first?.id,
            topInset: metrics.spacing.xs, bottomInset: metrics.spacing.md, core: core
        ) { row, selected in
            AnyView(
                NamedPortRowView(row: row, selected: selected)
                    .contentShape(Rectangle())
                    .onRowClick(select: { onSelect(row) }, activate: { onActivate() })
                    .onRightClick { onActions(row) }
                    .padding(.horizontal, metrics.spacing.md))
        }
    }
}

private struct NamedPortRowView: View {
    @Environment(\.metrics) private var metrics
    let row: NamedPortRow
    let selected: Bool
    @State private var hovered = false

    private var fill: Color {
        if selected { return Theme.Colors.selection }
        if hovered { return Theme.Colors.rowHover }
        return .clear
    }

    private var title: String {
        switch row {
        case .save(let draft, nil):
            String(localized: "Name Port \(String(draft.port)) “\(draft.name)”")
        case .save(let draft, _):
            String(localized: "Rename Port \(String(draft.port)) to “\(draft.name)”")
        case .entry(let entry): entry.name
        }
    }

    private var symbol: String {
        if case .save = row { return "tag.circle.fill" }
        return CommandID.namedPorts.sfSymbol
    }

    private var port: Int {
        switch row {
        case .save(let draft, _): draft.port
        case .entry(let entry): entry.port
        }
    }

    var body: some View {
        HStack(spacing: metrics.spacing.lg) {
            IconTile(symbol: symbol, tint: SettingsTab.ports.tint, extent: IconCache.appIconBody)
                .frame(width: metrics.size.resultRowIcon, height: metrics.size.resultRowIcon)
            Text(verbatim: title)
                .font(metrics.typography.rowTitle)
                .lineLimit(1)
            Spacer(minLength: metrics.spacing.lg)
            Text(verbatim: String(port))
                .font(metrics.typography.rowTrailing.monospacedDigit())
                .foregroundStyle(Theme.Colors.textSecondary)
        }
        .padding(.horizontal, metrics.spacing.md)
        .padding(.vertical, metrics.spacing.xxs)
        .frame(minHeight: metrics.size.rowHeight)
        .background(
            RoundedRectangle(cornerRadius: metrics.radius.row, style: .continuous)
                .fill(fill)
        )
        .armedHover($hovered)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(verbatim: "\(title), \(port)"))
        .accessibilityAddTraits(selected ? [.isSelected] : [])
    }
}
