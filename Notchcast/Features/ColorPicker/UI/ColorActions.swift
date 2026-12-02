import Foundation

/// ⌘K rows every Color Picker screen shares, so a colour copies the same way wherever it is.
@MainActor
enum ColorActions {
    /// Copy and Paste, then every other notation under one header; the menu is one level deep.
    static func copyRows(
        for color: ColorValue, coordinator: ColorPickerCoordinator, vm: PaletteState,
        recording: Bool = true
    ) -> [PopoverMenuItem] {
        let chosen = coordinator.format(for: color)
        var items = [
            PopoverMenuItem(
                title: String(localized: "Copy Color"), icon: .symbol("doc.on.doc"), shortcut: "↵",
                detail: chosen.string(for: color)
            ) {
                coordinator.copy(color, recording: recording)
            },
            PopoverMenuItem(
                title: vm.pasteTarget?.pasteTitle ?? String(localized: "Paste to Active App"),
                icon: .paste(vm.pasteTarget, fallback: "doc.on.clipboard"), shortcut: "⌘↵"
            ) {
                coordinator.paste(color)
            }
        ]
        let others = ColorFormat.pickerFormats.map { $0.keepingAlpha(of: color) }
            .filter { $0 != chosen }
        for (index, format) in others.enumerated() {
            items.append(
                PopoverMenuItem(
                    title: format.title, icon: .blank,
                    sectionTitle: index == 0 ? String(localized: "Copy as") : nil,
                    startsSection: index == 0,
                    detail: format.string(for: color)
                ) {
                    coordinator.copy(color, as: format, recording: recording)
                })
        }
        return items
    }

    /// The lookups a colour leads to: its names, and every notation at once.
    static func lookupRows(
        for color: ColorValue, coordinator: ColorPickerCoordinator
    ) -> [PopoverMenuItem] {
        let text = ColorFormat.hexWithAlpha.string(for: color)
        return [
            PopoverMenuItem(
                title: CommandID.colorNames.name, systemImage: CommandID.colorNames.sfSymbol,
                startsSection: true
            ) {
                coordinator.showNames(text: text)
            },
            PopoverMenuItem(
                title: CommandID.convertColor.name, systemImage: CommandID.convertColor.sfSymbol
            ) {
                coordinator.showConvert(text: text)
            },
            PopoverMenuItem(
                title: CommandID.colorWheel.name, systemImage: CommandID.colorWheel.sfSymbol
            ) {
                coordinator.showWheel(startingAt: color)
            }
        ]
    }

    /// Several colours as one text: a list, JSON, or CSS.
    static func exportRows(
        _ colors: [ColorValue], coordinator: ColorPickerCoordinator, recording: Bool,
        sectionTitle: String
    ) -> [PopoverMenuItem] {
        ColorExport.allCases.enumerated().map { index, export in
            PopoverMenuItem(
                title: export.title, systemImage: export.systemImage,
                sectionTitle: index == 0 ? sectionTitle : nil, startsSection: index == 0
            ) {
                coordinator.copy(colors, as: export, recording: recording)
            }
        }
    }
}
