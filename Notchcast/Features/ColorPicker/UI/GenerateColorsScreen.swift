import SwiftUI

/// The search field is a description; ↵ asks the AI feature's default model for a palette.
struct GenerateColorsScreen: PaletteScreen {
    let coordinator: ColorPickerCoordinator
    let core: AppCore
    let vm: PaletteState
    let openActions: () -> Void

    let rows: [ColorListItem]
    private let colors: [ColorValue]
    private let prompt: String

    init(
        coordinator: ColorPickerCoordinator, core: AppCore, vm: PaletteState,
        openActions: @escaping () -> Void
    ) {
        self.coordinator = coordinator
        self.core = core
        self.vm = vm
        self.openActions = openActions
        prompt = vm.query.trimmingCharacters(in: .whitespacesAndNewlines)
        // Shown only for the description that produced them; an edited one awaits its own ↵.
        if case .loaded(let asked, let colors) = coordinator.session.generation, asked == prompt {
            self.colors = colors
        } else {
            colors = []
        }
        rows = colors.enumerated().map { index, color in
            ColorListItem(
                id: "\(index)-\(ColorFormat.hexWithAlpha.string(for: color))", color: color,
                title: coordinator.formatted(color))
        }
    }

    var primaryActionTitle: String {
        rows.isEmpty ? CommandID.generateColors.name : String(localized: "Copy Color")
    }

    let actsWithoutRows = true

    func isPrimaryActionEnabled(at selection: Int) -> Bool {
        !rows.isEmpty || (!prompt.isEmpty && coordinator.session.generation != .loading(prompt))
    }

    private func color(at selection: Int) -> ColorValue? {
        colors.indices.contains(selection) ? colors[selection] : nil
    }

    func activate(at selection: Int) {
        guard let color = color(at: selection) else {
            coordinator.generate(prompt: prompt)
            return
        }
        coordinator.copy(color)
    }

    func secondary(at selection: Int) -> Bool {
        guard let color = color(at: selection) else { return false }
        coordinator.paste(color)
        return true
    }

    func perform(_ shortcut: PaletteShortcut, at selection: Int) -> Bool {
        guard shortcut == .restart, !prompt.isEmpty else { return false }
        regenerate()
        return true
    }

    private func regenerate() {
        coordinator.session.generation = .idle
        coordinator.generate(prompt: prompt)
    }

    func actions(at selection: Int) -> PopoverMenuContent? {
        guard let color = color(at: selection) else { return nil }
        var items = ColorActions.copyRows(for: color, coordinator: coordinator, vm: vm)
        items += ColorActions.exportRows(
            colors, coordinator: coordinator, recording: true,
            sectionTitle: String(localized: "All Colors"))
        items.append(
            PopoverMenuItem(
                title: String(localized: "Save All to History"), systemImage: "clock.arrow.circlepath"
            ) {
                coordinator.store.record(colors)
                coordinator.report(String(localized: "Saved \(colors.count) colors to history"))
            })
        items.append(
            PopoverMenuItem(
                title: String(localized: "Generate Again"), systemImage: "arrow.clockwise",
                startsSection: true, shortcut: "⌘R", action: regenerate))
        items += ColorActions.lookupRows(for: color, coordinator: coordinator)
        return PopoverMenuContent(header: coordinator.formatted(color), items: items)
    }

    func body(selection: Int, scroll: ScrollIntent) -> AnyView {
        guard !rows.isEmpty else { return AnyView(statusView) }
        let selected = color(at: selection)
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
                    color: selected, title: selected.map(coordinator.formatted) ?? "",
                    lines: [selected.flatMap(coordinator.names.name(for:))].compactMap { $0 })
            })
    }

    @ViewBuilder
    private var statusView: some View {
        switch coordinator.session.generation {
        case .loading(let asked) where asked == prompt:
            EmptyResults(
                text: String(localized: "Generating colors…"), detail: asked, systemImage: "sparkles")
        case .failed(let asked, let message) where asked == prompt:
            EmptyResults(
                text: message, detail: String(localized: "Press ↵ to try again."),
                systemImage: "sparkles")
        default:
            EmptyResults(
                text: String(localized: "Describe a palette"),
                detail: String(localized: """
                    Such as “sunset over the sea” or “calm colors for a bank”, then press ↵.
                    """),
                systemImage: "sparkles")
        }
    }
}
