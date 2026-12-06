import Foundation

/// One pinned folder. The path is its identity, kept `~`-relative so a backup means the same folder on another Mac.
struct PinnedFolder: Equatable, Hashable, Identifiable, Sendable {
    let path: String
    /// Nil shows the folder's own Finder name.
    var name: String?

    var id: String { path }

    var customName: String? {
        guard let name, !name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return nil }
        return name
    }

    func expandedPath(homeDirectory: URL) -> String {
        PinnedFolders.expand(path, homeDirectory: homeDirectory)
    }

    func url(homeDirectory: URL) -> URL {
        URL(filePath: expandedPath(homeDirectory: homeDirectory), directoryHint: .isDirectory)
    }
}

/// The ordered list behind Pinned Folders, stored as a plist array so Settings' mirror and a backup carry it as is.
struct PinnedFolders: Equatable, Sendable {
    private(set) var folders: [PinnedFolder]

    init(_ folders: [PinnedFolder] = []) {
        var seen = Set<String>()
        self.folders = folders.filter { !$0.path.isEmpty && seen.insert($0.path).inserted }
    }

    /// Entries without a path are dropped rather than failing the whole list.
    init(stored: [[String: String]]) {
        self.init(stored.compactMap { entry in entry["path"].map { PinnedFolder(path: $0, name: entry["name"]) } })
    }

    var stored: [[String: String]] {
        folders.map { folder in
            var entry = ["path": folder.path]
            if let name = folder.customName { entry["name"] = name }
            return entry
        }
    }

    var isEmpty: Bool { folders.isEmpty }

    /// What a Mac that never pinned anything starts with: Downloads, Desktop, Documents and home.
    static let starter = PinnedFolders(
        ["~/Downloads", "~/Desktop", "~/Documents", "~"].map { PinnedFolder(path: $0) })

    static func storedPath(for absolutePath: String, homeDirectory: URL) -> String {
        let path = URL(filePath: absolutePath).standardizedFileURL.path(percentEncoded: false)
        let trimmed = path.count > 1 && path.hasSuffix("/") ? String(path.dropLast()) : path
        let home = homeDirectory.standardizedFileURL.path(percentEncoded: false)
        let homePath = home.count > 1 && home.hasSuffix("/") ? String(home.dropLast()) : home
        if trimmed == homePath { return "~" }
        if trimmed.hasPrefix(homePath + "/") { return "~" + trimmed.dropFirst(homePath.count) }
        return trimmed
    }

    static func expand(_ path: String, homeDirectory: URL) -> String {
        guard path == "~" || path.hasPrefix("~/") else { return path }
        let home = homeDirectory.standardizedFileURL.path(percentEncoded: false)
        let homePath = home.count > 1 && home.hasSuffix("/") ? String(home.dropLast()) : home
        return homePath + path.dropFirst()
    }

    /// Appends the folders not already pinned and returns how many were new.
    @discardableResult
    mutating func add(absolutePaths: [String], homeDirectory: URL) -> Int {
        let before = folders.count
        self = PinnedFolders(
            folders + absolutePaths.map { PinnedFolder(path: Self.storedPath(for: $0, homeDirectory: homeDirectory)) })
        return folders.count - before
    }

    mutating func remove(_ id: PinnedFolder.ID) {
        folders.removeAll { $0.id == id }
    }

    func canMove(_ id: PinnedFolder.ID, up: Bool) -> Bool {
        guard let index = folders.firstIndex(where: { $0.id == id }) else { return false }
        return up ? index > 0 : index < folders.count - 1
    }

    mutating func move(_ id: PinnedFolder.ID, up: Bool) {
        guard canMove(id, up: up), let index = folders.firstIndex(where: { $0.id == id }) else { return }
        folders.swapAt(index, up ? index - 1 : index + 1)
    }

    mutating func move(fromOffsets source: IndexSet, toOffset destination: Int) {
        let moving = source.sorted().filter(folders.indices.contains).map { folders[$0] }
        let before = source.filter { $0 < destination }.count
        var remaining = folders
        for index in source.sorted(by: >) where remaining.indices.contains(index) { remaining.remove(at: index) }
        let target = min(max(destination - before, 0), remaining.count)
        remaining.insert(contentsOf: moving, at: target)
        folders = remaining
    }

    /// A blank name, or the folder's own, goes back to following Finder.
    mutating func rename(_ id: PinnedFolder.ID, to name: String, systemName: String) {
        guard let index = folders.firstIndex(where: { $0.id == id }) else { return }
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        folders[index].name = trimmed.isEmpty || trimmed == systemName ? nil : trimmed
    }

    /// Matches the shown name first, then the path, so `dev` finds `~/Development` named "Code" too.
    func matching(_ query: String, displayName: (PinnedFolder) -> String) -> [PinnedFolder] {
        let typed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !typed.isEmpty else { return folders }
        return folders.filter {
            displayName($0).localizedStandardContains(typed) || $0.path.localizedStandardContains(typed)
        }
    }
}
