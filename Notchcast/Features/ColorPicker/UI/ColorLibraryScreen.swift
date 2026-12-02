import SwiftUI

/// Organize Colors and Favorite Colors: one history, all of it or the favourites alone.
struct ColorLibraryScreen: PaletteScreen {
    let coordinator: ColorPickerCoordinator
    let core: AppCore
    let vm: PaletteState
    let openActions: () -> Void

    let rows: [ColorListItem]
    private let saved: [String: SavedColor]
    private let history: ColorHistory
    private let session: ColorPickerSession

    init(
        coordinator: ColorPickerCoordinator, core: AppCore, vm: PaletteState,
        openActions: @escaping () -> Void
    ) {
        self.coordinator = coordinator
        self.core = core
        self.vm = vm
        self.openActions = openActions
        session = coordinator.session
        history = coordinator.store.history
        let query = vm.query.trimmingCharacters(in: .whitespacesAndNewlines)
        let matches: (SavedColor) -> Bool = { saved in
            query.isEmpty || [
                coordinator.formatted(saved.color), saved.key, saved.title ?? "", saved.group ?? ""
            ].contains { $0.localizedCaseInsensitiveContains(query) }
        }
        let selected = coordinator.session.selected
        let items: [(SavedColor, String?)]
        switch coordinator.session.libraryFilter {
        case .favorites:
            items = history.favorites.filter(matches).map { ($0, nil) }
        case .all:
            items = history.sections(matching: matches).flatMap { section in
                section.items.map { ($0, Self.title(of: section.kind)) }
            }
        }
        rows = items.map { saved, section in
            ColorListItem(
                id: saved.id.uuidString, color: saved.color, title: coordinator.formatted(saved.color),
                subtitle: saved.title,
                accessory: section == nil ? saved.group.map(ColorGroups.display) : nil,
                section: section, isFavorite: saved.isFavorite && saved.group != nil,
                isChecked: selected.contains(saved.id))
        }
        self.saved = Dictionary(
            items.map { ($0.0.id.uuidString, $0.0) }, uniquingKeysWith: { first, _ in first })
    }

    private static func title(of kind: ColorHistory.Section.Kind) -> String {
        switch kind {
        case .favorites: return String(localized: "Favorites")
        case .group(let group): return ColorGroups.display(group)
        case .history: return String(localized: "History")
        }
    }

    var primaryActionTitle: String {
        rows.isEmpty ? CommandID.pickColor.name : String(localized: "Copy Color")
    }

    let actsWithoutRows = true

    private func color(at selection: Int) -> SavedColor? {
        rows.indices.contains(selection) ? saved[rows[selection].id] : nil
    }

    /// The selection when there is one, else the highlighted row: what a bulk action acts on.
    private func targets(at selection: Int) -> [SavedColor] {
        let chosen = history.items.filter { session.selected.contains($0.id) }
        if !chosen.isEmpty { return chosen }
        return color(at: selection).map { [$0] } ?? []
    }

    func activate(at selection: Int) {
        guard let saved = color(at: selection) else {
            if rows.isEmpty { pick() }
            return
        }
        coordinator.copy(saved.color, recording: false)
    }

    func secondary(at selection: Int) -> Bool {
        guard let saved = color(at: selection) else { return false }
        coordinator.paste(saved.color)
        return true
    }

    func perform(_ shortcut: PaletteShortcut, at selection: Int) -> Bool {
        if shortcut == .newItem {
            pick()
            return true
        }
        guard let saved = color(at: selection) else { return false }
        let ids = Set(targets(at: selection).map(\.id))
        switch shortcut {
        case .edit: Task { await coordinator.editTitle(saved) }
        case .toggleFavorite: coordinator.toggleFavorite(ids)
        case .delete: Task { await coordinator.delete(ids) }
        case .deleteAll: Task { await coordinator.deleteAll() }
        default: return false
        }
        return true
    }

    private func pick() {
        Task { await coordinator.pickColor(returningTo: .colors) }
    }

    func actions(at selection: Int) -> PopoverMenuContent? {
        guard let saved = color(at: selection) else {
            return PopoverMenuContent(header: nil, items: [pickItem(startsSection: false)])
        }
        let targets = targets(at: selection)
        let ids = Set(targets.map(\.id))
        var items = ColorActions.copyRows(
            for: saved.color, coordinator: coordinator, vm: vm, recording: false)
        items.append(
            PopoverMenuItem(
                title: String(localized: "Edit Title"), systemImage: "pencil", startsSection: true,
                shortcut: "⌘E"
            ) {
                Task { await coordinator.editTitle(saved) }
            })
        items += organizeItems(saved, targets: targets, ids: ids)
        items += selectionItems(saved, targets: targets)
        items += groupItems(saved, targets: targets, ids: ids)
        items += ColorActions.lookupRows(for: saved.color, coordinator: coordinator)
        items.append(pickItem(startsSection: true))
        items += [
            PopoverMenuItem(
                title: ids.count > 1
                    ? String(localized: "Delete \(ids.count) Colors") : String(localized: "Delete Color"),
                systemImage: "trash", startsSection: true, shortcut: "⌃X", isDestructive: true
            ) {
                Task { await coordinator.delete(ids) }
            },
            PopoverMenuItem(
                title: String(localized: "Delete All Colors"), systemImage: "trash", shortcut: "⌃⇧X",
                isDestructive: true
            ) {
                Task { await coordinator.deleteAll() }
            }
        ]
        return PopoverMenuContent(header: coordinator.formatted(saved.color), items: items)
    }

    private func pickItem(startsSection: Bool) -> PopoverMenuItem {
        PopoverMenuItem(
            title: CommandID.pickColor.name, systemImage: CommandID.pickColor.sfSymbol,
            startsSection: startsSection, shortcut: "⌘N", action: pick)
    }

    private func organizeItems(
        _ saved: SavedColor, targets: [SavedColor], ids: Set<SavedColor.ID>
    ) -> [PopoverMenuItem] {
        let allFavorite = targets.allSatisfy(\.isFavorite)
        var items = [
            PopoverMenuItem(
                title: allFavorite
                    ? String(localized: "Remove from Favorites") : String(localized: "Add to Favorites"),
                systemImage: allFavorite ? "star.slash" : "star",
                sectionTitle: String(localized: "Organize"), startsSection: true, shortcut: "⇧⌘F"
            ) {
                coordinator.toggleFavorite(ids)
            }
        ]
        if history.canMoveFavorite(saved.id, up: true) {
            items.append(
                PopoverMenuItem(
                    title: String(localized: "Move Favorite Up"), systemImage: "arrow.up"
                ) {
                    coordinator.moveFavorite(saved.id, up: true)
                })
        }
        if history.canMoveFavorite(saved.id, up: false) {
            items.append(
                PopoverMenuItem(
                    title: String(localized: "Move Favorite Down"), systemImage: "arrow.down"
                ) {
                    coordinator.moveFavorite(saved.id, up: false)
                })
        }
        return items
    }

    private func selectionItems(_ saved: SavedColor, targets: [SavedColor]) -> [PopoverMenuItem] {
        let isSelected = session.selected.contains(saved.id)
        var items = [
            PopoverMenuItem(
                title: isSelected
                    ? String(localized: "Deselect Color") : String(localized: "Select Color"),
                systemImage: isSelected ? "circle" : "checkmark.circle",
                sectionTitle: String(localized: "Multiple Colors"), startsSection: true
            ) {
                if isSelected {
                    session.selected.remove(saved.id)
                } else {
                    session.selected.insert(saved.id)
                }
            }
        ]
        let visible = Set(rows.compactMap { self.saved[$0.id]?.id })
        if !visible.isSubset(of: session.selected) {
            items.append(
                PopoverMenuItem(
                    title: String(localized: "Select All Colors"), systemImage: "checkmark.circle.fill"
                ) {
                    session.selected.formUnion(visible)
                })
        }
        if !session.selected.isEmpty {
            items.append(
                PopoverMenuItem(
                    title: String(localized: "Clear Selection"), systemImage: "xmark.circle"
                ) {
                    session.selected = []
                })
            items += ColorActions.exportRows(
                targets.map(\.color), coordinator: coordinator, recording: false,
                sectionTitle: String(localized: "Copy \(targets.count) Selected Colors"))
        }
        return items
    }

    private func groupItems(
        _ saved: SavedColor, targets: [SavedColor], ids: Set<SavedColor.ID>
    ) -> [PopoverMenuItem] {
        let single = targets.count == 1
        let header = String(localized: "Groups")
        var items: [PopoverMenuItem] = []
        for group in history.groups where targets.contains(where: { $0.group != group }) {
            let name = ColorGroups.display(group)
            items.append(
                PopoverMenuItem(
                    title: single
                        ? String(localized: "Move Color to \(name)")
                        : String(localized: "Move \(targets.count) Colors to \(name)"),
                    systemImage: "folder", sectionTitle: items.isEmpty ? header : nil,
                    startsSection: items.isEmpty
                ) {
                    coordinator.moveToGroup(ids, group: group)
                })
        }
        items.append(
            PopoverMenuItem(
                title: single
                    ? String(localized: "Move Color to New Group…")
                    : String(localized: "Move \(targets.count) Colors to New Group…"),
                systemImage: "folder.badge.plus", sectionTitle: items.isEmpty ? header : nil,
                startsSection: items.isEmpty
            ) {
                Task { await coordinator.moveToNewGroup(ids) }
            })
        if targets.contains(where: { $0.group != nil }) {
            items.append(
                PopoverMenuItem(
                    title: single
                        ? String(localized: "Remove Color from Group")
                        : String(localized: "Remove \(targets.count) Colors from Group"),
                    systemImage: "folder.badge.minus"
                ) {
                    coordinator.removeFromGroup(ids)
                })
        }
        guard let group = saved.group else { return items }
        let members = history.items.filter { $0.group == group }.map(\.color)
        items += ColorActions.exportRows(
            members, coordinator: coordinator, recording: false,
            sectionTitle: String(localized: "Copy Group \(ColorGroups.display(group))"))
        items += [
            PopoverMenuItem(
                title: String(localized: "Rename Group…"), systemImage: "pencil", startsSection: true
            ) {
                Task { await coordinator.renameGroup(group) }
            },
            PopoverMenuItem(
                title: String(localized: "Delete Group…"), systemImage: "folder.badge.minus",
                isDestructive: true
            ) {
                Task { await coordinator.deleteGroup(group) }
            }
        ]
        return items
    }

    func body(selection: Int, scroll: ScrollIntent) -> AnyView {
        guard !rows.isEmpty else { return AnyView(emptyView) }
        let selected = color(at: selection)
        let list = ColorList(
            items: rows, selectedID: selected?.id.uuidString, scroll: scroll, core: core,
            onSelect: { item in vm.selection = rows.firstIndex(of: item) ?? 0 },
            onActivate: { item in
                vm.selection = rows.firstIndex(of: item) ?? 0
                activate(at: vm.selection)
            },
            onActions: { item in
                vm.selection = rows.firstIndex(of: item) ?? 0
                openActions()
            })
        return AnyView(
            ColorListLayout(list: list) {
                ColorDetailPane(
                    color: selected?.color,
                    title: selected.map { coordinator.formatted($0.color) } ?? "",
                    lines: selected.map(detailLines) ?? [])
            })
    }

    private func detailLines(_ saved: SavedColor) -> [String] {
        [saved.title, coordinator.names.name(for: saved.color), saved.group.map(ColorGroups.display),
            saved.date.formatted(date: .abbreviated, time: .shortened)].compactMap { $0 }
    }

    @ViewBuilder
    private var emptyView: some View {
        let query = vm.query.trimmingCharacters(in: .whitespacesAndNewlines)
        if !query.isEmpty {
            EmptyResults(text: String(localized: "No matching colors"))
        } else if session.libraryFilter == .favorites {
            EmptyResults(
                text: String(localized: "No favorite colors"),
                detail: String(localized: "Add colors to your favorites from Organize Colors."),
                systemImage: "star")
        } else {
            EmptyResults(
                text: String(localized: "No colors picked yet"),
                detail: String(localized: "Press ↵ to pick a color from the screen."),
                systemImage: "eyedropper")
        }
    }
}
