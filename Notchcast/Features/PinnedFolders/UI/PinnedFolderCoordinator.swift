import AppKit

/// Pinned Folders' actions; the list itself is `AppSettings.pinnedFolders`, so Settings edits it too.
@MainActor
final class PinnedFolderCoordinator {
    private let settings: AppSettings
    private let paletteCoordinator: PaletteCoordinator
    private unowned let core: AppCore
    private let homeDirectory = FileManager.default.homeDirectoryForCurrentUser

    init(settings: AppSettings, paletteCoordinator: PaletteCoordinator, core: AppCore) {
        self.settings = settings
        self.paletteCoordinator = paletteCoordinator
        self.core = core
    }

    var folders: [PinnedFolder] { settings.pinnedFolders.folders }

    func matching(_ query: String) -> [PinnedFolder] {
        settings.pinnedFolders.matching(query, displayName: displayName(of:))
    }

    func show(query: String = "") {
        paletteCoordinator.togglePalette(mode: .pinnedFolders, seeding: query.isEmpty ? nil : query)
    }

    func url(of folder: PinnedFolder) -> URL { folder.url(homeDirectory: homeDirectory) }

    func displayName(of folder: PinnedFolder) -> String {
        folder.customName ?? PinnedFolderNames.systemName(of: url(of: folder))
    }

    func canMove(_ folder: PinnedFolder, up: Bool) -> Bool {
        settings.pinnedFolders.canMove(folder.id, up: up)
    }

    func open(_ folder: PinnedFolder) {
        let url = url(of: folder)
        let name = displayName(of: folder)
        paletteCoordinator.hidePalette(restoreFocus: false)
        Task {
            do {
                _ = try await NSWorkspace.shared.open(url, configuration: NSWorkspace.OpenConfiguration())
            } catch {
                await core.showNotice(
                    title: String(localized: "Couldn’t Open \(name)"), message: error.localizedDescription,
                    symbol: "folder", tone: .danger)
            }
        }
    }

    func showInFinder(_ folder: PinnedFolder) {
        paletteCoordinator.hidePalette(restoreFocus: false)
        AppLauncher.showInFinder(url(of: folder))
    }

    func copyPath(_ folder: PinnedFolder) {
        guard Paster.copyPlainText(folder.expandedPath(homeDirectory: homeDirectory)) else { return }
        core.showMessage(String(localized: "Copied path"))
    }

    func unpin(_ folder: PinnedFolder) {
        settings.pinnedFolders.remove(folder.id)
    }

    func move(_ folder: PinnedFolder, up: Bool) {
        settings.pinnedFolders.move(folder.id, up: up)
    }

    /// The panel can't share the screen with the palette, so the palette steps aside and comes back.
    func pinFolders() {
        paletteCoordinator.hidePalette(restoreFocus: false)
        let chosen = Self.chooseFolders()
        settings.pinnedFolders.add(absolutePaths: chosen.map(\.path), homeDirectory: homeDirectory)
        show()
    }

    /// Shared with the Settings pane, which runs in its own process.
    static func chooseFolders() -> [URL] {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.canCreateDirectories = true
        panel.allowsMultipleSelection = true
        panel.prompt = String(localized: "Pin")
        panel.message = String(localized: "Choose the folders to pin.")
        // Notchcast is an accessory app, so the panel opens behind the frontmost app without this.
        NSApp.activate(ignoringOtherApps: true)
        guard panel.runModal() == .OK else { return [] }
        return panel.urls
    }
}

/// Finder's names for pinned folders, read once per path: a lookup per row render is a filesystem call.
@MainActor
enum PinnedFolderNames {
    private static var names: [String: String] = [:]

    static func systemName(of url: URL) -> String {
        if let name = names[url.path] { return name }
        let name = FileManager.default.displayName(atPath: url.path)
        names[url.path] = name
        return name
    }
}
