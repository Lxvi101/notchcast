import SwiftUI

/// The names closest to the typed colour, nearest first, one row per name across every list.
struct ColorNamesScreen: PaletteScreen {
    /// Enough to scan for a better word, few enough that the tail still resembles the colour.
    private static let shownNames = 30

    let coordinator: ColorPickerCoordinator
    let core: AppCore
    let vm: PaletteState
    let openActions: () -> Void

    let rows: [ColorListItem]
    private let target: ColorValue?
    private let matches: [ColorNameTable.Match]

    init(
        coordinator: ColorPickerCoordinator, core: AppCore, vm: PaletteState,
        openActions: @escaping () -> Void
    ) {
        self.coordinator = coordinator
        self.core = core
        self.vm = vm
        self.openActions = openActions
        let names = coordinator.names
        let typed = vm.query.trimmingCharacters(in: .whitespacesAndNewlines)
        // Empty, it names the latest pick: the colour the reader most likely wants named.
        let target =
            typed.isEmpty
            ? coordinator.store.history.items.first?.color
            : ColorInput.parse(typed, named: names.color(named:))
        self.target = target
        matches = target.map { names.nearest(to: $0, limit: Self.shownNames) } ?? []
        rows = matches.enumerated().map { index, match in
            ColorListItem(
                id: "\(index)-\(match.entry.list.rawValue)-\(match.entry.name)",
                color: match.entry.color,
                title: match.entry.name, subtitle: ColorFormat.hex.string(for: match.entry.color),
                accessory: match.entry.list.title,
                section: typed.isEmpty ? String(localized: "Names for Your Latest Pick") : nil)
        }
    }

    var primaryActionTitle: String { String(localized: "Copy Name") }

    private func match(at selection: Int) -> ColorNameTable.Match? {
        matches.indices.contains(selection) ? matches[selection] : nil
    }

    func activate(at selection: Int) {
        guard let match = match(at: selection) else { return }
        coordinator.copyText(match.entry.name)
    }

    func secondary(at selection: Int) -> Bool {
        guard let match = match(at: selection) else { return false }
        coordinator.copy(match.entry.color, recording: false)
        return true
    }

    func actions(at selection: Int) -> PopoverMenuContent? {
        guard let match = match(at: selection) else { return nil }
        let color = match.entry.color
        var items = [
            PopoverMenuItem(
                title: String(localized: "Copy Name"), icon: .symbol("textformat"), shortcut: "↵"
            ) {
                coordinator.copyText(match.entry.name)
            },
            PopoverMenuItem(
                title: String(localized: "Copy Color"), icon: .symbol("doc.on.doc"), shortcut: "⌘↵",
                detail: coordinator.formatted(color)
            ) {
                coordinator.copy(color, recording: false)
            }
        ]
        items += ColorActions.lookupRows(for: color, coordinator: coordinator).filter {
            $0.title != CommandID.colorNames.name
        }
        return PopoverMenuContent(header: match.entry.name, items: items)
    }

    func body(selection: Int, scroll: ScrollIntent) -> AnyView {
        guard target != nil, !rows.isEmpty else {
            let typed = !vm.query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            return AnyView(
                EmptyResults(
                    text: typed
                        ? String(localized: "Not a color Notchcast can read")
                        : String(localized: "Type a color to name it"),
                    detail: String(localized: "Such as #FF6363 or rgb(255 99 99)."),
                    systemImage: "tag"))
        }
        let selected = match(at: selection)
        let list = ColorList(
            items: rows, selectedID: rows.indices.contains(selection) ? rows[selection].id : nil,
            scroll: scroll, core: core,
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
                    color: selected?.entry.color, title: selected?.entry.name ?? "",
                    lines: selected.map { match in
                        [ColorFormat.hex.string(for: match.entry.color), match.entry.list.title]
                    } ?? [])
            })
    }
}
