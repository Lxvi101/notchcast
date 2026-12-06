import Foundation

/// Brings the list from XNotch's retired Folders extension into Pinned Folders, once, before it is ever edited here.
enum XNotchFoldersMigration {
    static func file(homeDirectory: URL) -> URL {
        homeDirectory.appending(
            path: "Library/Application Support/XNotch/ExtensionData/folders/folders.json", directoryHint: .notDirectory)
    }

    /// Nil when Pinned Folders has been saved already or XNotch left nothing to bring over.
    static func folders(hasStoredList: Bool, data: Data?, homeDirectory: URL) -> PinnedFolders? {
        guard !hasStoredList, let data,
            let entries = try? JSONDecoder().decode([Entry].self, from: data)
        else { return nil }
        return PinnedFolders(
            entries.map { entry in
                PinnedFolder(
                    path: PinnedFolders.storedPath(for: entry.path, homeDirectory: homeDirectory),
                    name: entry.name)
            })
    }

    private struct Entry: Decodable {
        let path: String
        let name: String?
    }
}
