import Foundation

/// What each host's registry on disk says is installed, and why a host could not be read.
struct AgentPluginListing: Equatable, Sendable {
    var plugins: [AgentPlugin] = []
    var problems: [AgentPlugin.Host: String] = [:]
}

/// Reads Claude Code's and Codex's plugin registries directly, never their CLIs. Blocking.
struct AgentPluginScanner: Sendable {
    let home: String
    let environment: [String: String]

    init(home: String = NSHomeDirectory(), environment: [String: String] = ProcessInfo.processInfo.environment) {
        self.home = home
        self.environment = environment
    }

    private func configured(_ variable: String, default fallback: String) -> String {
        let value = environment[variable]?.trimmingCharacters(in: .whitespaces) ?? ""
        return value.isEmpty ? (home as NSString).appendingPathComponent(fallback) : value
    }

    var claudeHome: String { configured("CLAUDE_CONFIG_DIR", default: ".claude") }
    var codexHome: String { configured("CODEX_HOME", default: ".codex") }

    func scan() -> AgentPluginListing {
        var listing = AgentPluginListing()
        switch claudePlugins() {
        case .success(let plugins): listing.plugins += plugins
        case .failure(let problem): listing.problems[.claudeCode] = problem.reason
        }
        switch codexPlugins() {
        case .success(let plugins): listing.plugins += plugins
        case .failure(let problem): listing.problems[.codex] = problem.reason
        }
        return listing
    }

    func claudePlugins() -> Result<[AgentPlugin], AgentPluginParser.FormatError> {
        guard FileManager.default.fileExists(atPath: claudeHome) else {
            return .failure(.init(reason: String(localized: "No Claude Code configuration was found.")))
        }
        let registry = (claudeHome as NSString).appendingPathComponent("plugins/installed_plugins.json")
        guard let data = FileManager.default.contents(atPath: registry) else { return .success([]) }
        let installs: [AgentPluginParser.ClaudeInstall]
        do {
            installs = try AgentPluginParser.claudeInstalls(data)
        } catch {
            return .failure(error)
        }
        var settingsCache: [String: [String: Bool]] = [:]
        func enabled(in file: String) -> [String: Bool] {
            if let cached = settingsCache[file] { return cached }
            let value = AgentPluginParser.claudeEnabledPlugins(FileManager.default.contents(atPath: file))
            settingsCache[file] = value
            return value
        }
        return .success(
            installs.map { install in
                let settings: String? =
                    switch install.scope {
                    case "user": (claudeHome as NSString).appendingPathComponent("settings.json")
                    case "project": install.projectPath.map { ($0 as NSString).appendingPathComponent(".claude/settings.json") }
                    case "local":
                        install.projectPath.map { ($0 as NSString).appendingPathComponent(".claude/settings.local.json") }
                    default: nil
                    }
                return AgentPluginParser.claudePlugin(install, enabled: settings.flatMap { enabled(in: $0)[install.pluginID] })
            })
    }

    func codexPlugins() -> Result<[AgentPlugin], AgentPluginParser.FormatError> {
        guard FileManager.default.fileExists(atPath: codexHome) else {
            return .failure(.init(reason: String(localized: "No Codex configuration was found.")))
        }
        let config = (codexHome as NSString).appendingPathComponent("config.toml")
        let enabled = (try? String(contentsOfFile: config, encoding: .utf8)).map(AgentPluginParser.codexEnabledPlugins) ?? [:]
        let cache = (codexHome as NSString).appendingPathComponent("plugins/cache")
        var plugins: [AgentPlugin] = []
        for marketplace in visibleFolders(in: cache) {
            let marketplacePath = (cache as NSString).appendingPathComponent(marketplace)
            for folder in visibleFolders(in: marketplacePath) {
                let pluginPath = (marketplacePath as NSString).appendingPathComponent(folder)
                guard let version = AgentPluginParser.preferredVersionFolder(visibleFolders(in: pluginPath)) else {
                    continue
                }
                let versionPath = (pluginPath as NSString).appendingPathComponent(version)
                let manifest = FileManager.default.contents(
                    atPath: (versionPath as NSString).appendingPathComponent(".codex-plugin/plugin.json"))
                    .map(AgentPluginParser.codexManifest)
                let pluginID = "\(folder)@\(marketplace)"
                plugins.append(
                    AgentPlugin(
                        host: .codex, pluginID: pluginID, name: manifest?.name ?? folder,
                        version: manifest?.version ?? version, marketplace: marketplace,
                        enabled: enabled[pluginID], path: versionPath, description: manifest?.description))
            }
        }
        return .success(plugins)
    }

    private func visibleFolders(in directory: String) -> [String] {
        ((try? FileManager.default.contentsOfDirectory(atPath: directory)) ?? [])
            .filter { name in
                var isDirectory: ObjCBool = false
                let path = (directory as NSString).appendingPathComponent(name)
                return !name.hasPrefix(".") && FileManager.default.fileExists(atPath: path, isDirectory: &isDirectory)
                    && isDirectory.boolValue
            }
            .sorted()
    }
}
