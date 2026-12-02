import SwiftUI

/// The main colours of the image selected in Finder, most of the picture first.
struct ExtractedColorsScreen: PaletteScreen {
    let coordinator: ColorPickerCoordinator
    let core: AppCore
    let vm: PaletteState
    let openActions: () -> Void

    let rows: [ColorListItem]
    private let swatches: [DominantColors.Swatch]
    private let imageName: String?

    init(
        coordinator: ColorPickerCoordinator, core: AppCore, vm: PaletteState,
        openActions: @escaping () -> Void
    ) {
        self.coordinator = coordinator
        self.core = core
        self.vm = vm
        self.openActions = openActions
        let query = vm.query.trimmingCharacters(in: .whitespacesAndNewlines)
        if case .loaded(let url, let all) = coordinator.session.extraction {
            imageName = url.lastPathComponent
            swatches = all.filter {
                query.isEmpty || coordinator.formatted($0.color).localizedCaseInsensitiveContains(query)
            }
        } else {
            imageName = nil
            swatches = []
        }
        rows = swatches.enumerated().map { index, swatch in
            ColorListItem(
                id: "\(index)-\(ColorFormat.hexWithAlpha.string(for: swatch.color))",
                color: swatch.color,
                title: coordinator.formatted(swatch.color),
                accessory: swatch.share.formatted(.percent.precision(.fractionLength(0))))
        }
    }

    var primaryActionTitle: String { String(localized: "Copy Color") }

    private func swatch(at selection: Int) -> DominantColors.Swatch? {
        swatches.indices.contains(selection) ? swatches[selection] : nil
    }

    func activate(at selection: Int) {
        guard let swatch = swatch(at: selection) else { return }
        coordinator.copy(swatch.color)
    }

    func secondary(at selection: Int) -> Bool {
        guard let swatch = swatch(at: selection) else { return false }
        coordinator.paste(swatch.color)
        return true
    }

    func actions(at selection: Int) -> PopoverMenuContent? {
        guard let swatch = swatch(at: selection) else { return nil }
        var items = ColorActions.copyRows(for: swatch.color, coordinator: coordinator, vm: vm)
        items += ColorActions.exportRows(
            swatches.map(\.color), coordinator: coordinator, recording: true,
            sectionTitle: String(localized: "All Colors"))
        items += ColorActions.lookupRows(for: swatch.color, coordinator: coordinator)
        return PopoverMenuContent(header: coordinator.formatted(swatch.color), items: items)
    }

    func body(selection: Int, scroll: ScrollIntent) -> AnyView {
        switch coordinator.session.extraction {
        case .idle:
            return AnyView(Color.clear)
        case .loading(let url):
            return AnyView(
                EmptyResults(
                    text: String(localized: "Reading colors…"), detail: url.lastPathComponent,
                    systemImage: "photo"))
        case .failed(let message):
            return AnyView(
                EmptyResults(
                    text: message,
                    detail: String(localized: "Select an image in Finder, then run this command again."),
                    systemImage: "photo"))
        case .loaded:
            break
        }
        guard !rows.isEmpty else {
            return AnyView(
                EmptyResults(text: String(localized: "No matching colors"), systemImage: "photo"))
        }
        let selected = swatch(at: selection)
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
                    color: selected?.color,
                    title: selected.map { coordinator.formatted($0.color) } ?? "",
                    lines: [selected.flatMap { coordinator.names.name(for: $0.color) }, imageName]
                        .compactMap { $0 })
            })
    }
}
