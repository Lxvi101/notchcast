import SwiftUI

/// Kill Process Listening on Port's one inline field in root search: the port.
@MainActor
enum PortArgumentAccessory {
    static let fieldID = "port"

    static func make(
        entry: AppEntry, vm: PaletteState, metrics: InterfaceMetrics,
        focus: FocusState<String?>.Binding, onSubmit: @escaping () -> Void
    ) -> PaletteHeaderAccessory? {
        guard CommandCatalog.command(for: entry) == .killListeningProcess else { return nil }
        let arguments = [InlineArgument(id: fieldID, title: String(localized: "Port"))]
        let key = PaletteState.argumentKey(entry.id, fieldID)
        let value = { (_: String) in
            Binding(get: { vm.commandArguments[key] ?? "" }, set: { vm.commandArguments[key] = $0 })
        }
        let owed = (vm.commandArguments[key] ?? "").isEmpty ? fieldID : nil
        return PaletteHeaderAccessory(
            width: InlineArgumentFields.totalWidth(for: arguments, hasIcon: true, metrics: metrics),
            fieldNames: [fieldID],
            firstIncompleteField: owed,
            view: AnyView(
                InlineArgumentFields(
                    arguments: arguments, symbol: CommandID.killListeningProcess.sfSymbol,
                    tint: CommandID.killListeningProcess.tint, value: value, focused: focus,
                    openOptions: { _ in },
                    // ↵ in an empty field moves focus there rather than running with no port.
                    onSubmit: {
                        guard (vm.commandArguments[key] ?? "").isEmpty else { return onSubmit() }
                        focus.wrappedValue = fieldID
                    }
                )
                .id(entry.id)))
    }

    /// The typed port, keyed the way the launch funnel passes arguments on.
    static func values(for entry: AppEntry, vm: PaletteState) -> [String: String] {
        let typed = vm.commandArguments[PaletteState.argumentKey(entry.id, fieldID)] ?? ""
        return typed.isEmpty ? [:] : [fieldID: typed]
    }
}
