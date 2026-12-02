import SwiftUI

/// Caffeinate For… and Caffeinate Until take their value inline in root search, like a quicklink.
@MainActor
enum KeepAwakeArgumentsAccessory {
    static let fieldID = "value"

    static func make(
        entry: AppEntry, vm: PaletteState, metrics: InterfaceMetrics,
        focus: FocusState<String?>.Binding, onSubmit: @escaping () -> Void
    ) -> PaletteHeaderAccessory? {
        guard let command = CommandCatalog.command(for: entry), command.takesKeepAwakeArgument else {
            return nil
        }
        let title =
            command == .caffeinateFor ? String(localized: "Duration") : String(localized: "Time")
        // Optional: left empty, ↵ opens the screen of quick choices instead.
        let arguments = [InlineArgument(id: fieldID, title: title, isOptional: true)]
        let key = PaletteState.argumentKey(entry.id, fieldID)
        let value = { (_: String) in
            Binding(get: { vm.commandArguments[key] ?? "" }, set: { vm.commandArguments[key] = $0 })
        }
        return PaletteHeaderAccessory(
            width: InlineArgumentFields.totalWidth(for: arguments, hasIcon: true, metrics: metrics),
            fieldNames: arguments.map(\.id),
            firstIncompleteField: nil,
            view: AnyView(
                InlineArgumentFields(
                    arguments: arguments, symbol: command.sfSymbol, tint: command.tint, value: value,
                    focused: focus, openOptions: { _ in }, onSubmit: onSubmit
                )
                .id(entry.id)))
    }

    /// What the run funnel is handed: the typed value, or nothing when the field was left empty.
    static func value(for entry: AppEntry, vm: PaletteState) -> [String: String] {
        let typed = vm.commandArguments[PaletteState.argumentKey(entry.id, fieldID)] ?? ""
        return typed.isEmpty ? [:] : [fieldID: typed]
    }
}
