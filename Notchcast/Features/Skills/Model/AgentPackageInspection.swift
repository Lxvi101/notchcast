import Foundation

/// What inspecting a local skill or plugin folder found. Nothing in it was run or installed.
struct AgentPackageInspection: Equatable, Sendable, Identifiable {
    enum Kind: String, Sendable {
        case skill
        case agentPlugin
        case claudePlugin
        case codexPlugin
        case unknown

        var title: String {
            switch self {
            case .skill: String(localized: "Agent Skill")
            case .agentPlugin: String(localized: "Agent Plugin")
            case .claudePlugin: String(localized: "Claude Code plugin")
            case .codexPlugin: String(localized: "Codex plugin")
            case .unknown: String(localized: "Unknown")
            }
        }

        /// Host layouts are recognized, but only the portable formats are checked in full.
        var isHostSpecific: Bool { self == .claudePlugin || self == .codexPlugin }
    }

    struct Issue: Equatable, Sendable, Identifiable {
        enum Level: Sendable { case error, warning }
        let level: Level
        let path: String
        let message: String

        var id: String { "\(level)|\(path)|\(message)" }
    }

    struct Skill: Equatable, Sendable, Identifiable {
        var name: String
        let path: String
        var description: String?
        var license: String?
        var compatibility: String?
        var metadata: [(key: String, value: String)] = []
        var allowedTools: String?
        var valid = true
        var files: [String] = []

        var id: String { path }

        static func == (lhs: Self, rhs: Self) -> Bool {
            lhs.name == rhs.name && lhs.path == rhs.path && lhs.description == rhs.description
                && lhs.license == rhs.license && lhs.compatibility == rhs.compatibility
                && lhs.metadata.map(\.key) == rhs.metadata.map(\.key)
                && lhs.metadata.map(\.value) == rhs.metadata.map(\.value)
                && lhs.allowedTools == rhs.allowedTools && lhs.valid == rhs.valid && lhs.files == rhs.files
        }
    }

    struct MCPServer: Equatable, Sendable, Identifiable {
        let name: String
        let type: String
        var valid = true

        var id: String { name }
    }

    let root: String

    var id: String { root }
    var kind: Kind = .unknown
    var name: String?
    var description: String?
    var version: String?
    var skills: [Skill] = []
    var mcpServers: [MCPServer] = []
    var entries: [String] = []
    var issues: [Issue] = []

    var errorCount: Int { issues.filter { $0.level == .error }.count }
    var valid: Bool { errorCount == 0 }

    var validationSummary: String {
        if kind.isHostSpecific { return String(localized: "Host-specific validation not run") }
        if !valid { return String(localized: "Issues found") }
        return issues.isEmpty ? String(localized: "Passed") : String(localized: "Passed with warnings")
    }

    mutating func add(_ level: Issue.Level, _ path: String, _ message: String) {
        issues.append(Issue(level: level, path: path.isEmpty ? "." : path, message: message))
    }
}

/// The Agent Skills and Agent Plugins v1 rules that need no filesystem.
enum AgentPackageRules {
    static let pluginSchema = "https://agent-plugins.org/schemas/1.0.0/plugin.schema.json"
    static let mcpSchema = "https://agent-plugins.org/schemas/1.0.0/mcp.schema.json"
    static let resourceLimit = 500
    private static let skillNamePattern = #"^[a-z0-9]+(?:-[a-z0-9]+)*$"#
    private static let pluginNamePattern = #"^(?!.*(?:--|\.\.))[a-z0-9](?:[a-z0-9.-]*[a-z0-9])?$"#
    private static let manifestKeys: Set<String> = [
        "$schema", "name", "version", "description", "author", "homepage", "repository", "license",
        "keywords", "extensions"
    ]

    static func isValidSkillName(_ name: String, folder: String) -> Bool {
        name.count <= 64 && name == folder
            && name.range(of: skillNamePattern, options: .regularExpression) != nil
    }

    /// Checks a SKILL.md's frontmatter into `skill`, reporting into `result`.
    static func checkSkillMetadata(
        _ metadata: SkillYAMLValue, skill: inout AgentPackageInspection.Skill, folder: String,
        filePath: String, into result: inout AgentPackageInspection
    ) {
        guard let entries = metadata.entries else {
            result.add(.error, filePath, String(localized: "Frontmatter must be a YAML mapping"))
            return
        }
        func value(_ key: String) -> SkillYAMLValue? { entries.first { $0.key == key }?.value }
        if let name = value("name")?.string, isValidSkillName(name, folder: folder) {
            skill.name = name
        } else {
            result.add(
                .error, filePath, String(localized: "Invalid name or name does not match the skill directory"))
        }
        if let description = value("description")?.string, (1...1024).contains(description.count) {
            skill.description = description
        } else {
            result.add(.error, filePath, String(localized: "description must be 1–1024 characters"))
        }
        switch value("license") {
        case nil: break
        case .string(let license)?: skill.license = license
        default: result.add(.error, skill.path, String(localized: "license must be a string"))
        }
        switch value("compatibility") {
        case nil: break
        case .string(let text)? where (1...500).contains(text.count): skill.compatibility = text
        default: result.add(.error, skill.path, String(localized: "compatibility must be 1–500 characters"))
        }
        switch value("metadata") {
        case nil: break
        case .map(let pairs)? where pairs.allSatisfy({ $0.value.string != nil }):
            skill.metadata = pairs.map { ($0.key, $0.value.string ?? "") }
        default: result.add(.error, skill.path, String(localized: "metadata must map strings to strings"))
        }
        switch value("allowed-tools") {
        case nil: break
        case .string(let tools)?: skill.allowedTools = tools
        default: result.add(.error, skill.path, String(localized: "allowed-tools must be a string"))
        }
    }

    /// True when the manifest is valid enough to go on to its components.
    static func checkManifest(_ manifest: [String: Any], into result: inout AgentPackageInspection) -> Bool {
        let file = "plugin.json"
        if manifest["$schema"] as? String != pluginSchema {
            result.add(.error, file, String(localized: "Unsupported or missing $schema"))
        }
        if let name = manifest["name"] as? String, name.count <= 64,
            name.range(of: pluginNamePattern, options: .regularExpression) != nil
        {
            result.name = name
        } else {
            result.add(.error, file, String(localized: "Invalid plugin name"))
        }
        for key in ["version", "description", "homepage", "repository", "license"]
        where manifest[key] != nil && !(manifest[key] is String) {
            result.add(.error, file, String(localized: "\(key) must be a string"))
        }
        if let author = manifest["author"] {
            let fields = author as? [String: Any]
            let valid = fields?.allSatisfy { ["name", "email", "url"].contains($0.key) && $0.value is String }
            if valid != true {
                result.add(.error, file, String(localized: "author must contain only name, email, and url strings"))
            }
        }
        if let keywords = manifest["keywords"], !((keywords as? [Any])?.allSatisfy { $0 is String } ?? false) {
            result.add(.error, file, String(localized: "keywords must be an array of strings"))
        }
        if let extensions = manifest["extensions"], !(extensions is [String: Any]) {
            result.add(.warning, file, String(localized: "Ignoring non-object extensions"))
        }
        for key in manifest.keys.sorted() where !manifestKeys.contains(key) {
            result.add(.warning, file, String(localized: "Ignoring unknown field: \(key)"))
        }
        result.description = manifest["description"] as? String
        result.version = manifest["version"] as? String
        return result.valid
    }

    /// Why an HTTP server entry is unsafe, or nil when it is fine. Plain http only to loopback.
    static func httpServerProblems(_ server: [String: Any]) -> [String] {
        var problems: [String] = []
        if !isSecureURL(server["url"]) { problems.append(String(localized: "Invalid or insecure MCP URL")) }
        if let headers = server["headers"] {
            if let fields = headers as? [String: Any], fields.values.allSatisfy({ $0 is String }) {
                var names = Set<String>()
                for (name, value) in fields.sorted(by: { $0.key < $1.key }) {
                    if !names.insert(name.lowercased()).inserted {
                        problems.append(String(localized: "Duplicate HTTP header name"))
                    }
                    if !isValidHeaderName(name) || !isValidHeaderValue(value as? String ?? "") {
                        problems.append(String(localized: "Invalid HTTP header field"))
                    }
                }
            } else {
                problems.append(String(localized: "headers must map strings to strings"))
            }
        }
        if server.keys.contains(where: { !["type", "url", "headers"].contains($0) }) {
            problems.append(String(localized: "Unknown HTTP server field"))
        }
        return problems
    }

    private static func isSecureURL(_ value: Any?) -> Bool {
        guard let text = value as? String, let components = URLComponents(string: text),
            let scheme = components.scheme?.lowercased(), ["http", "https"].contains(scheme),
            components.user == nil, components.password == nil, components.fragment == nil,
            let host = components.host, !host.isEmpty
        else { return false }
        return scheme == "https" || isLoopback(host)
    }

    static func isLoopback(_ rawHost: String) -> Bool {
        let host = rawHost.trimmingCharacters(in: CharacterSet(charactersIn: "[]")).lowercased()
        if host == "localhost" || host == "::1" { return true }
        let octets = host.split(separator: ".", omittingEmptySubsequences: false)
        guard octets.count == 4, octets[0] == "127" else { return false }
        return octets.allSatisfy { UInt8($0) != nil && !$0.isEmpty }
    }

    /// RFC 9110 token characters.
    private static func isValidHeaderName(_ name: String) -> Bool {
        let token = CharacterSet(charactersIn: "!#$%&'*+-.^_`|~").union(.alphanumerics)
        return !name.isEmpty && name.unicodeScalars.allSatisfy { $0.isASCII && token.contains($0) }
    }

    private static func isValidHeaderValue(_ value: String) -> Bool {
        value.unicodeScalars.allSatisfy { $0 == "\t" || ($0.value >= 0x20 && $0.value != 0x7F) }
    }
}
