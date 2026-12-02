import Foundation

/// Inspects a local skill or plugin folder against Agent Skills and Agent Plugins v1. It only
/// reads, and never follows a link out of the package. Blocking: run it off the main actor.
struct AgentPackageInspector: Sendable {
    struct Failure: Error, Equatable, Sendable {
        let message: String
    }

    let home: String

    init(home: String = NSHomeDirectory()) {
        self.home = home
    }

    func inspect(_ input: String) throws(Failure) -> AgentPackageInspection {
        let trimmed = input.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { throw Failure(message: String(localized: "Enter a local package folder.")) }
        var expanded = trimmed
        if expanded == "~" { expanded = home }
        if expanded.hasPrefix("~/") { expanded = (home as NSString).appendingPathComponent(String(expanded.dropFirst(2))) }
        if !expanded.hasPrefix("/") { expanded = (home as NSString).appendingPathComponent(expanded) }
        guard let root = InstalledSkillScanner.realPath(expanded) else {
            throw Failure(message: String(localized: "Nothing exists at this path."))
        }
        var isDirectory: ObjCBool = false
        guard FileManager.default.fileExists(atPath: root, isDirectory: &isDirectory), isDirectory.boolValue else {
            throw Failure(message: String(localized: "Choose a package folder, not a file."))
        }
        var walk = Walk(root: root)
        walk.result.entries = ((try? FileManager.default.contentsOfDirectory(atPath: root)) ?? []).sorted().map { name in
            Walk.isPlainDirectory((root as NSString).appendingPathComponent(name)) ? name + "/" : name
        }
        walk.run()
        return walk.result
    }

    private struct Walk {
        let root: String
        var result: AgentPackageInspection

        init(root: String) {
            self.root = root
            result = AgentPackageInspection(root: root)
        }

        mutating func run() {
            if lexists(join("plugin.json")) {
                result.kind = .agentPlugin
                if let manifest = readJSON(join("plugin.json")),
                    AgentPackageRules.checkManifest(manifest, into: &result)
                {
                    inspectSkillsFolder()
                    inspectMCP()
                }
            } else if lexists(join("SKILL.md")) {
                result.kind = .skill
                inspectSkill(root)
                result.name = result.skills.first?.name
                result.description = result.skills.first?.description
            } else {
                for (kind, manifestPath) in [
                    (AgentPackageInspection.Kind.claudePlugin, ".claude-plugin/plugin.json"),
                    (.codexPlugin, ".codex-plugin/plugin.json")
                ] where lexists(join(manifestPath)) {
                    result.kind = kind
                    let manifest = readJSON(join(manifestPath))
                    result.name = manifest?["name"] as? String
                    result.description = manifest?["description"] as? String
                    result.version = manifest?["version"] as? String
                    inspectSkillsFolder()
                    result.add(
                        .warning, manifestPath,
                        String(localized: "Host-specific manifest and components are recognized but not fully validated"))
                    break
                }
            }
            if result.kind == .unknown {
                result.add(.error, ".", String(localized: "No Agent Skill or Plugin manifest found"))
            }
        }

        // MARK: Paths

        func join(_ relative: String) -> String { (root as NSString).appendingPathComponent(relative) }

        func relative(_ path: String) -> String {
            if path == root { return "" }
            return path.hasPrefix(root + "/") ? String(path.dropFirst(root.count + 1)) : path
        }

        static func inside(_ base: String, _ target: String) -> Bool {
            let target = normalized(target)
            return target == base || target.hasPrefix(base == "/" ? "/" : base + "/")
        }

        func lexists(_ path: String) -> Bool { InstalledSkillScanner.lexists(path) }

        /// `.` and `..` resolved by spelling alone; unlike `standardizingPath` it keeps `/private`.
        static func normalized(_ path: String) -> String {
            var parts: [Substring] = []
            for part in path.split(separator: "/") {
                if part == "." { continue }
                if part == ".." {
                    if !parts.isEmpty { parts.removeLast() }
                    continue
                }
                parts.append(part)
            }
            return "/" + parts.joined(separator: "/")
        }

        static func isPlainDirectory(_ path: String) -> Bool {
            (try? FileManager.default.attributesOfItem(atPath: path))?[.type] as? FileAttributeType == .typeDirectory
        }

        enum Item { case file, directory, other }

        /// The item behind `path` once links resolve, refused when that leaves the package.
        mutating func safeStat(_ path: String) -> Item? {
            guard let target = InstalledSkillScanner.realPath(path) else {
                if lexists(path) { result.add(.error, relative(path), String(localized: "Path is a dangling symlink")) }
                return nil
            }
            guard Self.inside(root, target) else {
                result.add(.error, relative(path), String(localized: "Path resolves outside the package root"))
                return nil
            }
            var isDirectory: ObjCBool = false
            guard FileManager.default.fileExists(atPath: target, isDirectory: &isDirectory) else { return nil }
            if isDirectory.boolValue { return .directory }
            let type = (try? FileManager.default.attributesOfItem(atPath: target))?[.type] as? FileAttributeType
            return type == .typeRegular ? .file : .other
        }

        /// A path that stays in the package even through a missing tail under a linked parent.
        func containedPath(_ value: String) -> Bool {
            let path = Self.normalized(join(value))
            guard Self.inside(root, path) else { return false }
            var ancestor = path
            while Self.inside(root, ancestor) {
                if let real = InstalledSkillScanner.realPath(ancestor) { return Self.inside(root, real) }
                ancestor = (ancestor as NSString).deletingLastPathComponent
            }
            return false
        }

        mutating func readJSON(_ path: String) -> [String: Any]? {
            guard let item = safeStat(path) else { return nil }
            guard item == .file else {
                result.add(.error, relative(path), String(localized: "Expected a regular JSON file"))
                return nil
            }
            if let data = FileManager.default.contents(atPath: path),
                let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any]
            {
                return object
            }
            result.add(.error, relative(path), String(localized: "Expected a JSON object"))
            return nil
        }

        // MARK: Skills

        mutating func inspectSkillsFolder() {
            let folder = join("skills")
            guard let item = safeStat(folder) else { return }
            guard item == .directory else {
                result.add(.error, "skills", String(localized: "Expected skills/ to be a directory"))
                return
            }
            for name in ((try? FileManager.default.contentsOfDirectory(atPath: folder)) ?? []).sorted() {
                let child = (folder as NSString).appendingPathComponent(name)
                if safeStat(child) == .directory { inspectSkill(child) }
            }
        }

        mutating func inspectSkill(_ directory: String) {
            let file = (directory as NSString).appendingPathComponent("SKILL.md")
            guard let item = safeStat(file) else { return }
            guard item == .file else {
                result.add(.error, relative(file), String(localized: "Expected a regular SKILL.md file"))
                return
            }
            let errorsBefore = result.errorCount
            let folder = (directory as NSString).lastPathComponent
            let skillPath = relative(directory)
            var skill = AgentPackageInspection.Skill(name: folder, path: skillPath.isEmpty ? "." : skillPath)
            let text = FileManager.default.contents(atPath: file).flatMap { String(data: $0, encoding: .utf8) } ?? ""
            let document = SkillDocument(text)
            if document.frontmatterSource == nil {
                result.add(.error, relative(file), String(localized: "SKILL.md needs YAML frontmatter"))
            } else if let error = document.metadataError {
                result.add(.error, relative(file), error.message)
            } else if let metadata = document.metadata {
                AgentPackageRules.checkSkillMetadata(
                    metadata, skill: &skill, folder: folder, filePath: relative(file), into: &result)
            }
            skill.files = resourceFiles(in: directory)
            skill.valid = result.errorCount == errorsBefore
            result.skills.append(skill)
        }

        mutating func resourceFiles(in directory: String) -> [String] {
            var files: [String] = []
            var visited = Set<String>()
            var inspected = 0
            var truncated = false
            func walk(_ path: String) {
                guard let real = InstalledSkillScanner.realPath(path), visited.insert(real).inserted else { return }
                for name in ((try? FileManager.default.contentsOfDirectory(atPath: path)) ?? []).sorted() {
                    if inspected >= AgentPackageRules.resourceLimit {
                        if !truncated {
                            result.add(
                                .warning, relative(directory),
                                String(localized: "Resource list truncated at \(AgentPackageRules.resourceLimit) entries"))
                        }
                        truncated = true
                        return
                    }
                    inspected += 1
                    let child = (path as NSString).appendingPathComponent(name)
                    switch safeStat(child) {
                    case .directory?: walk(child)
                    case .file? where child != (directory as NSString).appendingPathComponent("SKILL.md"):
                        files.append(String(child.dropFirst(directory.count + 1)))
                    default: break
                    }
                }
            }
            walk(directory)
            return files.sorted()
        }

        // MARK: MCP

        mutating func inspectMCP() {
            let path = join("mcp.json")
            guard safeStat(path) != nil, let config = readJSON(path) else { return }
            guard config["$schema"] as? String == AgentPackageRules.mcpSchema,
                let servers = config["mcpServers"] as? [String: Any],
                config.keys.allSatisfy({ ["$schema", "mcpServers"].contains($0) })
            else {
                result.add(.error, "mcp.json", String(localized: "Invalid MCP configuration schema"))
                return
            }
            for name in servers.keys.sorted() {
                result.mcpServers.append(server(name, servers[name]))
            }
        }

        mutating func server(_ name: String, _ value: Any?) -> AgentPackageInspection.MCPServer {
            let fields = value as? [String: Any]
            var server = AgentPackageInspection.MCPServer(name: name, type: fields?["type"] as? String ?? "unknown")
            func fail(_ message: String) {
                server.valid = false
                result.add(.error, "mcp.json:\(name)", message)
            }
            guard let fields else {
                fail(String(localized: "Server must be an object"))
                return server
            }
            switch fields["type"] as? String {
            case "stdio":
                for problem in stdioProblems(fields) { fail(problem) }
            case "streamable-http", "sse":
                for problem in AgentPackageRules.httpServerProblems(fields) { fail(problem) }
            default:
                fail(String(localized: "Unsupported MCP transport"))
            }
            return server
        }

        mutating func stdioProblems(_ fields: [String: Any]) -> [String] {
            var problems: [String] = []
            let command = fields["command"] as? String
            if let command, command.hasPrefix("./") {
                if !containedPath(command) {
                    problems.append(String(localized: "Command escapes package root"))
                } else if safeStat(join(command)) != .file {
                    problems.append(String(localized: "Plugin-relative command must be an existing file"))
                }
            } else if command.map({ $0.range(of: #"^[^\s/\\]+$"#, options: .regularExpression) == nil }) ?? true {
                problems.append(String(localized: "Invalid stdio command"))
            }
            if let cwdValue = fields["cwd"] {
                if let cwd = cwdValue as? String {
                    problems += cwdProblems(cwd)
                } else {
                    problems.append(String(localized: "Invalid stdio cwd"))
                }
            }
            if let arguments = fields["args"], !((arguments as? [Any])?.allSatisfy { $0 is String } ?? false) {
                problems.append(String(localized: "args must be strings"))
            }
            if let environment = fields["env"] {
                let values = environment as? [String: Any]
                if !(values?.values.allSatisfy { $0 is String } ?? false) {
                    problems.append(String(localized: "env must map strings to strings"))
                }
                if values?.keys.contains(where: { ["PLUGIN_ROOT", "PLUGIN_DATA"].contains($0.uppercased()) }) == true {
                    problems.append(String(localized: "env must not override PLUGIN_ROOT or PLUGIN_DATA"))
                }
            }
            if fields.keys.contains(where: { !["type", "command", "args", "env", "cwd"].contains($0) }) {
                problems.append(String(localized: "Unknown stdio server field"))
            }
            return problems
        }

        mutating func cwdProblems(_ cwd: String) -> [String] {
            let dataVariable = "${PLUGIN_DATA}"
            let rootVariable = "${PLUGIN_ROOT}"
            if cwd == dataVariable || cwd.hasPrefix(dataVariable + "/") {
                let dataRoot = join(".plugin-data")
                let suffix = String(cwd.dropFirst(dataVariable.count))
                let resolved = Self.normalized(dataRoot + suffix)
                return Self.inside(dataRoot, resolved) ? [] : [String(localized: "cwd escapes PLUGIN_DATA")]
            }
            let relativeCwd =
                cwd == rootVariable
                ? "./" : cwd.hasPrefix(rootVariable + "/") ? "./" + cwd.dropFirst(rootVariable.count + 1) : cwd
            guard relativeCwd.hasPrefix("./"), containedPath(relativeCwd) else {
                return [String(localized: "cwd escapes package root")]
            }
            return safeStat(join(relativeCwd)) == .directory
                ? [] : [String(localized: "Plugin-relative cwd must be an existing directory")]
        }
    }
}
