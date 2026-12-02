import Foundation

/// A plugin installed in Claude Code or Codex, read from that host's own registry on disk.
struct AgentPlugin: Equatable, Sendable, Identifiable {
    enum Host: String, CaseIterable, Sendable {
        case claudeCode = "Claude Code"
        case codex = "Codex"

        /// A product name, so it is never translated.
        var title: String { rawValue }

        var executable: String {
            switch self {
            case .claudeCode: "claude"
            case .codex: "codex"
            }
        }
    }

    enum Action: Sendable {
        case enable, disable, remove
    }

    let host: Host
    /// `name@marketplace`, what the host's own CLI takes.
    let pluginID: String
    let name: String
    var version: String?
    var scope: String?
    var projectPath: String?
    var marketplace: String?
    /// Nil when the host's settings say nothing either way.
    var enabled: Bool?
    var path: String?
    var description: String?

    /// One plugin can be installed in several projects, so the id alone is not unique.
    var id: String { [host.rawValue, pluginID, scope ?? "", projectPath ?? ""].joined(separator: ":") }

    /// Project and local installs belong to their project, which only that project's CLI changes.
    var isManageableHere: Bool { host == .codex || scope == "user" }

    /// The host CLI invocation for an action, or nil where only the owning project may change it.
    func command(_ action: Action) -> [String]? {
        switch host {
        case .claudeCode:
            guard scope == "user" else { return nil }
            switch action {
            case .remove:
                return ["plugin", "uninstall", pluginID, "--scope", "user", "--keep-data", "--json"]
            case .enable: return ["plugin", "enable", pluginID, "--scope", "user", "--json"]
            case .disable: return ["plugin", "disable", pluginID, "--scope", "user", "--json"]
            }
        case .codex:
            guard case .remove = action else { return nil }
            return ["plugin", "remove", pluginID, "--json"]
        }
    }
}

enum AgentPluginParser {
    struct FormatError: Error, Equatable {
        let reason: String
    }

    /// One Claude Code install record; v2 files list several per plugin, v1 files one.
    struct ClaudeInstall: Equatable, Sendable {
        let pluginID: String
        let scope: String?
        let projectPath: String?
        let installPath: String?
        let version: String?
    }

    static func claudeInstalls(_ data: Data) throws(FormatError) -> [ClaudeInstall] {
        guard let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
            let plugins = object["plugins"] as? [String: Any]
        else { throw FormatError(reason: String(localized: "installed_plugins.json has no plugin list.")) }
        var installs: [ClaudeInstall] = []
        for (pluginID, value) in plugins.sorted(by: { $0.key < $1.key }) {
            let records = (value as? [[String: Any]]) ?? (value as? [String: Any]).map { [$0] } ?? []
            for record in records {
                installs.append(
                    ClaudeInstall(
                        pluginID: pluginID, scope: record["scope"] as? String,
                        projectPath: record["projectPath"] as? String,
                        installPath: record["installPath"] as? String,
                        version: record["version"] as? String))
            }
        }
        return installs
    }

    /// `enabledPlugins` from a Claude Code settings file; anything unreadable says nothing.
    static func claudeEnabledPlugins(_ data: Data?) -> [String: Bool] {
        guard let data, let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
            let enabled = object["enabledPlugins"] as? [String: Any]
        else { return [:] }
        // A JSON 1 bridges to `Bool` too, so only a real boolean counts.
        return enabled.compactMapValues { value in
            guard let number = value as? NSNumber, CFGetTypeID(number) == CFBooleanGetTypeID() else { return nil }
            return number.boolValue
        }
    }

    static func claudePlugin(_ install: ClaudeInstall, enabled: Bool?) -> AgentPlugin {
        AgentPlugin(
            host: .claudeCode, pluginID: install.pluginID,
            name: String(install.pluginID.split(separator: "@").first ?? Substring(install.pluginID)),
            version: install.version, scope: install.scope, projectPath: install.projectPath,
            marketplace: install.pluginID.split(separator: "@").dropFirst().first.map(String.init),
            enabled: enabled, path: install.installPath)
    }

    /// `[plugins."id"] enabled = …` tables from Codex's config.toml; the rest is ignored.
    static func codexEnabledPlugins(_ toml: String) -> [String: Bool] {
        var result: [String: Bool] = [:]
        var current: String?
        for rawLine in toml.split(whereSeparator: \.isNewline) {
            let line = rawLine.trimmingCharacters(in: .whitespaces)
            if line.hasPrefix("[") {
                current = pluginTableID(line)
                continue
            }
            guard let current, line.hasPrefix("enabled") else { continue }
            let parts = line.split(separator: "=", maxSplits: 1)
            guard parts.count == 2, parts[0].trimmingCharacters(in: .whitespaces) == "enabled" else {
                continue
            }
            let value = parts[1].split(separator: "#").first?.trimmingCharacters(in: .whitespaces)
            if value == "true" { result[current] = true }
            if value == "false" { result[current] = false }
        }
        return result
    }

    private static func pluginTableID(_ header: String) -> String? {
        guard header.hasPrefix("[plugins."), header.hasSuffix("]"), !header.hasPrefix("[[") else {
            return nil
        }
        var key = String(header.dropFirst("[plugins.".count).dropLast())
            .trimmingCharacters(in: .whitespaces)
        if key.count >= 2, let quote = key.first, quote == "\"" || quote == "'", key.last == quote {
            key = String(key.dropFirst().dropLast())
        }
        return key.contains(".") && !key.contains("@") ? nil : key
    }

    /// `.codex-plugin/plugin.json`: what the plugin calls itself.
    static func codexManifest(_ data: Data) -> (name: String?, version: String?, description: String?) {
        guard let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            return (nil, nil, nil)
        }
        return (
            object["name"] as? String, object["version"] as? String, object["description"] as? String
        )
    }

    /// The cache keeps one folder per version beside a `latest` alias; the highest version wins.
    static func preferredVersionFolder(_ names: [String]) -> String? {
        names.filter { $0 != "latest" && !$0.hasPrefix(".") }
            .max { $0.compare($1, options: .numeric) == .orderedAscending }
    }
}
