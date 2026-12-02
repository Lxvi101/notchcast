import Foundation

/// settings.json spells the names as an object keyed by port: `{ "3000": "Next.js" }`.
extension PortNames: SettingsFileValue {
    init?(settingsJSON: SettingsFileJSON) {
        guard let members = settingsJSON.members else { return nil }
        var stored: [String: String] = [:]
        for member in members {
            guard let name = member.value.string, PortNumber.parse(member.key) != nil else {
                return nil
            }
            stored[member.key] = name
        }
        self.init(stored: stored)
    }

    var settingsJSON: SettingsFileJSON {
        .object(
            entries.map { SettingsFileJSON.Member(key: String($0.port), value: .string($0.name)) })
    }
}
