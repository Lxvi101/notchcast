import SwiftUI

/// Caffeinate While: the regular apps running when it opened; the Mac stays awake until one quits.
struct KeepAwakeAppsScreen: PaletteScreen {
    let coordinator: KeepAwakeCoordinator
    let core: AppCore
    let rows: [KeepAwakeRow]
    private let apps: [KeepAwakeRunningApp]

    init(coordinator: KeepAwakeCoordinator, core: AppCore, query: String) {
        self.coordinator = coordinator
        self.core = core
        let typed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        let apps = coordinator.runningApps.filter {
            typed.isEmpty || $0.name.localizedStandardContains(typed)
        }
        var watched: Int32?
        if case .app(_, let processID)? = coordinator.active?.reason { watched = processID }
        self.apps = apps
        rows = apps.map { app in
            KeepAwakeRow(
                id: "app-\(app.processID)", title: app.name, icon: Self.icon(for: app),
                trailing: app.processID == watched ? String(localized: "Caffeinated") : nil)
        }
    }

    private static func icon(for app: KeepAwakeRunningApp) -> KeepAwakeRow.Icon {
        guard let url = app.bundleURL else { return .symbol("macwindow") }
        return .app(
            AppEntry(id: url.path, name: app.name, url: url, bundleID: app.bundleID, kind: .application))
    }

    var primaryActionTitle: String { String(localized: "Caffeinate While Running") }

    func hasActions(at selection: Int) -> Bool { false }

    func activate(at selection: Int) {
        guard apps.indices.contains(selection) else { return }
        coordinator.caffeinate(whileRunning: apps[selection])
    }

    func secondary(at selection: Int) -> Bool { false }

    func body(selection: Int, scroll: ScrollIntent) -> AnyView {
        guard !rows.isEmpty else {
            return AnyView(EmptyResults(text: String(localized: "No running apps match")))
        }
        let selectedID = rows.indices.contains(selection) ? rows[selection].id : nil
        return AnyView(
            KeepAwakeList(
                sections: [KeepAwakeSection(title: String(localized: "Running Apps"), rows: rows)],
                selectedID: selectedID, scroll: scroll, core: core,
                onActivate: { row in
                    guard let index = rows.firstIndex(of: row) else { return }
                    activate(at: index)
                }))
    }
}
