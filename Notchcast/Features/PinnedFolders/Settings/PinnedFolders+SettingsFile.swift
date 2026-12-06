import Foundation

/// settings.json lists the folders in order: `[{ "path": "~/Downloads" }, { "path": "~/Code", "name": "Code" }]`.
extension PinnedFolders: SettingsFileValue {
    init?(settingsJSON: SettingsFileJSON) {
        guard let items = settingsJSON.items else { return nil }
        var folders: [PinnedFolder] = []
        for item in items {
            guard let path = item["path"]?.string, !path.isEmpty else { return nil }
            folders.append(PinnedFolder(path: path, name: item["name"]?.string))
        }
        self.init(folders)
    }

    var settingsJSON: SettingsFileJSON {
        .array(
            folders.map { folder in
                var members = [SettingsFileJSON.Member(key: "path", value: .string(folder.path))]
                if let name = folder.customName { members.append(.init(key: "name", value: .string(name))) }
                return .object(members)
            })
    }
}
