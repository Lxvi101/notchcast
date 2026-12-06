import SwiftUI

/// Pinned Folders: the folders in their pinned order, filtered by name or path as you type.
struct PinnedFoldersScreen: PaletteScreen {
    let core: AppCore
    let vm: PaletteState
    let openActions: () -> Void
    let rows: [PinnedFolder]

    init(core: AppCore, vm: PaletteState, openActions: @escaping () -> Void) {
        self.core = core
        self.vm = vm
        self.openActions = openActions
        rows = core.pinnedFolderCoordinator.matching(vm.query)
    }

    private var coordinator: PinnedFolderCoordinator { core.pinnedFolderCoordinator }

    private var hasNoFolders: Bool { coordinator.folders.isEmpty }

    /// With nothing pinned, ↵ pins the first folder.
    var actsWithoutRows: Bool { hasNoFolders }

    var primaryActionTitle: String {
        hasNoFolders ? String(localized: "Pin Folder…") : String(localized: "Open Folder")
    }

    private func folder(at selection: Int) -> PinnedFolder? {
        rows.indices.contains(selection) ? rows[selection] : nil
    }

    func hasActions(at selection: Int) -> Bool { folder(at: selection) != nil || hasNoFolders }

    func activate(at selection: Int) {
        guard let folder = folder(at: selection) else {
            if hasNoFolders { coordinator.pinFolders() }
            return
        }
        coordinator.open(folder)
    }

    func secondary(at selection: Int) -> Bool {
        guard let folder = folder(at: selection) else { return false }
        coordinator.showInFinder(folder)
        return true
    }

    func perform(_ shortcut: PaletteShortcut, at selection: Int) -> Bool {
        switch shortcut {
        case .newItem:
            coordinator.pinFolders()
            return true
        case .favoriteSlot(let index):
            guard let folder = folder(at: index) else { return false }
            coordinator.open(folder)
            return true
        default: break
        }
        guard let folder = folder(at: selection) else { return false }
        switch shortcut {
        case .copyPath: coordinator.copyPath(folder)
        case .showInFinder: coordinator.showInFinder(folder)
        // Unpinning only forgets the shortcut, and ⌘N brings it back, so nothing asks first.
        case .delete, .commandDelete: coordinator.unpin(folder)
        default: return false
        }
        return true
    }

    func actions(at selection: Int) -> PopoverMenuContent? {
        let pin = PopoverMenuItem(
            title: String(localized: "Pin Folder…"), systemImage: "plus", startsSection: true,
            shortcut: "⌘N"
        ) { coordinator.pinFolders() }
        guard let folder = folder(at: selection) else {
            return hasNoFolders ? PopoverMenuContent(header: CommandID.pinnedFolders.name, items: [pin]) : nil
        }
        var items = [
            PopoverMenuItem(title: String(localized: "Open Folder"), systemImage: "folder", shortcut: "↵") {
                coordinator.open(folder)
            },
            PopoverMenuItem(
                title: String(localized: "Show in Finder"), systemImage: "magnifyingglass", shortcut: "⌘↵"
            ) { coordinator.showInFinder(folder) },
            PopoverMenuItem(
                title: String(localized: "Copy Path"), systemImage: "doc.on.clipboard", shortcut: "⌃⌘C"
            ) { coordinator.copyPath(folder) }
        ]
        // Moving through a filtered list would jump over rows the user can't see.
        if vm.query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            if coordinator.canMove(folder, up: true) {
                items.append(
                    PopoverMenuItem(
                        title: String(localized: "Move Up"), systemImage: "arrow.up", startsSection: true
                    ) { coordinator.move(folder, up: true) })
            }
            if coordinator.canMove(folder, up: false) {
                items.append(
                    PopoverMenuItem(
                        title: String(localized: "Move Down"), systemImage: "arrow.down",
                        startsSection: !coordinator.canMove(folder, up: true)
                    ) { coordinator.move(folder, up: false) })
            }
        }
        items.append(pin)
        items.append(
            PopoverMenuItem(
                title: String(localized: "Unpin Folder"), systemImage: "pin.slash", shortcut: "⌃X",
                isDestructive: true
            ) { coordinator.unpin(folder) })
        return PopoverMenuContent(header: coordinator.displayName(of: folder), items: items)
    }

    func body(selection: Int, scroll: ScrollIntent) -> AnyView {
        guard !rows.isEmpty else {
            if hasNoFolders {
                return AnyView(
                    EmptyResults(
                        text: String(localized: "No pinned folders"),
                        detail: String(localized: "Press ↵ to pin the folders you open most."),
                        systemImage: "folder"))
            }
            return AnyView(EmptyResults(text: String(localized: "No pinned folders match")))
        }
        let selectedID = folder(at: selection)?.id
        return AnyView(
            PinnedFolderList(
                rows: rows.map { folder in
                    PinnedFolderRow(
                        folder: folder, name: coordinator.displayName(of: folder),
                        path: (coordinator.url(of: folder).path as NSString).abbreviatingWithTildeInPath)
                },
                selectedID: selectedID, scroll: scroll, core: core,
                onSelect: { id in vm.selection = rows.firstIndex { $0.id == id } ?? vm.selection },
                onActivate: { id in
                    guard let folder = rows.first(where: { $0.id == id }) else { return }
                    coordinator.open(folder)
                },
                onActions: { id in
                    if let index = rows.firstIndex(where: { $0.id == id }) { vm.selection = index }
                    openActions()
                }))
    }
}
