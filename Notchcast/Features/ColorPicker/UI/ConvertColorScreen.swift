import SwiftUI

/// The search field is the colour; every notation of it is a row, ↵ copying the selected one.
struct ConvertColorScreen: PaletteScreen {
    let coordinator: ColorPickerCoordinator
    let core: AppCore
    let vm: PaletteState
    let openActions: () -> Void

    let rows: [ColorListItem]
    private let color: ColorValue?
    private let formats: [ColorFormat]

    init(
        coordinator: ColorPickerCoordinator, core: AppCore, vm: PaletteState,
        openActions: @escaping () -> Void
    ) {
        self.coordinator = coordinator
        self.core = core
        self.vm = vm
        self.openActions = openActions
        let names = coordinator.names
        let color = ColorInput.parse(vm.query, named: names.color(named:))
        self.color = color
        let formats = color.map(coordinator.convertFormats) ?? []
        self.formats = formats
        rows = color.map { color in
            formats.map { format in
                ColorListItem(
                    id: format.rawValue, color: color, title: format.title,
                    subtitle: format.string(for: color))
            }
        } ?? []
    }

    var primaryActionTitle: String { String(localized: "Copy Converted Color") }

    private func format(at selection: Int) -> ColorFormat? {
        formats.indices.contains(selection) ? formats[selection] : nil
    }

    func activate(at selection: Int) {
        guard let color, let format = format(at: selection) else { return }
        coordinator.copyConverted(color, as: format)
    }

    func secondary(at selection: Int) -> Bool {
        guard let color, let format = format(at: selection) else { return false }
        coordinator.paste(color, as: format)
        return true
    }

    func actions(at selection: Int) -> PopoverMenuContent? {
        guard let color, let format = format(at: selection) else { return nil }
        var items = [
            PopoverMenuItem(
                title: String(localized: "Copy \(format.title)"), icon: .symbol("doc.on.doc"),
                shortcut: "↵",
                detail: format.string(for: color)
            ) {
                coordinator.copyConverted(color, as: format)
            },
            PopoverMenuItem(
                title: vm.pasteTarget?.pasteTitle ?? String(localized: "Paste to Active App"),
                icon: .paste(vm.pasteTarget, fallback: "doc.on.clipboard"), shortcut: "⌘↵"
            ) {
                coordinator.paste(color, as: format)
            },
            PopoverMenuItem(
                title: String(localized: "Save to History"), systemImage: "clock.arrow.circlepath",
                startsSection: true
            ) {
                coordinator.store.record(color)
                coordinator.report(String(localized: "Saved to history"))
            }
        ]
        items += ColorActions.lookupRows(for: color, coordinator: coordinator)
        return PopoverMenuContent(header: format.title, items: items)
    }

    func body(selection: Int, scroll: ScrollIntent) -> AnyView {
        guard let color else {
            let typed = !vm.query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            return AnyView(
                EmptyResults(
                    text: typed
                        ? String(localized: "Not a color Notchcast can read")
                        : String(localized: "Enter a color"),
                    detail: String(localized: """
                        Type or paste a CSS color, such as #FF6363, rgb(255 99 99), \
                        oklch(70% 0.19 23) or rebeccapurple.
                        """),
                    systemImage: "paintpalette"))
        }
        let selected = rows.indices.contains(selection) ? rows[selection] : nil
        let list = ColorList(
            items: rows, selectedID: selected?.id, scroll: scroll, core: core,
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
                    color: color, title: coordinator.formatted(color),
                    lines: [coordinator.names.name(for: color)].compactMap { $0 })
            })
    }
}
