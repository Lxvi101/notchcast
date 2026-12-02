import AppKit

/// Where downloads land, and the panels that choose it and the tools; both processes use these.
@MainActor
enum MacTubeFolders {
    /// Expanded, with `~/Downloads/MacTube` standing in until a folder is chosen.
    static func outputFolder(chosen: String?) -> String {
        if let chosen, AppPaths.isFolderPath(chosen) { return (chosen as NSString).expandingTildeInPath }
        let fileManager = FileManager.default
        let downloads = fileManager.urls(for: .downloadsDirectory, in: .userDomainMask).first
            ?? fileManager.homeDirectoryForCurrentUser.appending(path: "Downloads", directoryHint: .isDirectory)
        return downloads.appending(path: "MacTube", directoryHint: .isDirectory).path
    }

    /// Stored `~`-relative where it can be, so the same setting means the same folder on every Mac.
    static func chooseOutputFolder(current: String?) -> String? {
        guard
            let url = FolderPicker.choose(
                message: String(localized: "Choose where MacTube saves downloads."),
                startingAt: URL(filePath: outputFolder(chosen: current), directoryHint: .isDirectory))
        else { return nil }
        return (url.path as NSString).abbreviatingWithTildeInPath
    }

    static func chooseTool(named name: String) -> String? {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = false
        panel.canChooseFiles = true
        panel.allowsMultipleSelection = false
        panel.showsHiddenFiles = true
        panel.treatsFilePackagesAsDirectories = true
        panel.prompt = String(localized: "Use This Tool")
        panel.message = String(localized: "Choose the \(name) executable MacTube should run.")
        panel.directoryURL = URL(filePath: MacTubeToolPolicy.packageDirectories[0], directoryHint: .isDirectory)
        // Notchcast is an accessory app, so the panel opens behind the frontmost app without this.
        NSApp.activate(ignoringOtherApps: true)
        guard panel.runModal() == .OK, let url = panel.url,
            FileManager.default.isExecutableFile(atPath: url.path)
        else { return nil }
        return url.path
    }
}
