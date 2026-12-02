import Foundation

/// Lists global skills the way `skills list -g` does, straight from each agent's folder, and
/// works out which of them the Skills CLI provably installed. Blocking: run it off the main actor.
struct InstalledSkillScanner: Sendable {
    let home: String
    let environment: [String: String]

    init(home: String = NSHomeDirectory(), environment: [String: String] = ProcessInfo.processInfo.environment) {
        self.home = home
        self.environment = environment
    }

    var canonicalDirectory: String { SkillAgentCatalog.canonicalDirectory(home: home) }

    var agents: [SkillAgent] {
        SkillAgentCatalog.agents(home: home, environment: environment, exists: exists)
    }

    func detectedAgents(in agents: [SkillAgent]) -> [SkillAgent] {
        agents.filter { $0.detectionPaths.contains(where: exists) }
    }

    func scan() -> [InstalledSkill] {
        let agents = agents
        let found = listSkills(agents: agents)
        let lockPath = SkillLock.path(home: home, environment: environment)
        let lock = FileManager.default.contents(atPath: lockPath).map(SkillLock.parse) ?? [:]
        return found.map { merge($0, lock: lock[$0.name]) }
            .sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
    }

    // MARK: - Listing

    private struct Scope {
        let path: String
        let agent: SkillAgent?
    }

    private func listSkills(agents: [SkillAgent]) -> [InstalledSkill] {
        let detected = detectedAgents(in: agents)
        var scopes = [Scope(path: canonicalDirectory, agent: nil)]
        for agent in detected where !scopes.contains(where: { $0.path == agent.globalSkillsDirectory }) {
            scopes.append(Scope(path: agent.globalSkillsDirectory, agent: agent))
        }
        // A skill installed for an agent that is no longer detected still lists.
        for agent in agents
        where !detected.contains(agent) && !scopes.contains(where: { $0.path == agent.globalSkillsDirectory })
            && exists(agent.globalSkillsDirectory)
        {
            scopes.append(Scope(path: agent.globalSkillsDirectory, agent: agent))
        }

        var order: [String] = []
        var records: [String: (path: String, agents: [String], locations: [String], description: String?)] = [:]
        var baseIndex: [String: BaseFolder] = [:]
        for scope in scopes {
            for (folder, document) in skillFolders(in: scope.path) {
                guard let name = document.name.map(Self.sanitized), !name.isEmpty else { continue }
                var holders: [String]
                if let agent = scope.agent {
                    holders = [agent.displayName]
                } else {
                    holders = detected.filter { agent in
                        let base = agent.readsCanonicalSkills ? canonicalDirectory : agent.globalSkillsDirectory
                        if baseIndex[base] == nil { baseIndex[base] = BaseFolder(path: base, scanner: self) }
                        return baseIndex[base]?.contains(folder: (folder as NSString).lastPathComponent, name: name)
                            ?? false
                    }.map(\.displayName)
                }
                if var record = records[name] {
                    for holder in holders where !record.agents.contains(holder) { record.agents.append(holder) }
                    if !record.locations.contains(folder) { record.locations.append(folder) }
                    records[name] = record
                } else {
                    order.append(name)
                    records[name] = (folder, holders, [folder], document.description.map(Self.sanitized))
                }
            }
        }
        return order.compactMap { name in
            records[name].map {
                InstalledSkill(
                    name: name, path: $0.path, agents: $0.agents, locations: $0.locations,
                    description: $0.description)
            }
        }
    }

    /// One agent's folder, read once per scan however many canonical skills ask about it.
    private final class BaseFolder {
        let entries: Set<String>
        private let path: String
        private let scanner: InstalledSkillScanner
        private lazy var names: Set<String> = Set(
            scanner.skillFolders(in: path).compactMap { $0.1.name.map(InstalledSkillScanner.sanitized) })

        init(path: String, scanner: InstalledSkillScanner) {
            self.path = path
            self.scanner = scanner
            entries = Set((try? FileManager.default.contentsOfDirectory(atPath: path)) ?? [])
        }

        func contains(folder: String, name: String) -> Bool {
            let candidates = [folder, InstalledSkillScanner.folderName(name), name.lowercased()
                .replacingOccurrences(of: "\\s+", with: "-", options: .regularExpression)
                .replacingOccurrences(of: "[/\\\\:\0]", with: "", options: .regularExpression)]
            if candidates.contains(where: entries.contains) { return true }
            return names.contains(name)
        }
    }

    /// Folders holding a SKILL.md with a name and description, as the CLI requires of a skill.
    fileprivate func skillFolders(in directory: String) -> [(String, SkillDocument)] {
        let names = ((try? FileManager.default.contentsOfDirectory(atPath: directory)) ?? []).sorted()
        return names.compactMap { name in
            let folder = (directory as NSString).appendingPathComponent(name)
            var isDirectory: ObjCBool = false
            guard FileManager.default.fileExists(atPath: folder, isDirectory: &isDirectory), isDirectory.boolValue,
                let data = FileManager.default.contents(atPath: (folder as NSString).appendingPathComponent("SKILL.md")),
                let text = String(data: data, encoding: .utf8)
            else { return nil }
            let document = SkillDocument(text)
            guard let skillName = document.name, !Self.sanitized(skillName).isEmpty,
                let description = document.description, !Self.sanitized(description).isEmpty
            else { return nil }
            return (folder, document)
        }
    }

    /// The CLI shows metadata on one line, with control characters removed.
    static func sanitized(_ text: String) -> String {
        SkillsCommandLine.strippingEscapes(text)
            .unicodeScalars.filter { $0 == "\n" || $0 == "\t" || !CharacterSet.controlCharacters.contains($0) }
            .map(String.init).joined()
            .replacingOccurrences(of: "[\\r\\n]+", with: " ", options: .regularExpression)
            .trimmingCharacters(in: .whitespaces)
    }

    /// The CLI's own folder spelling for a skill name.
    static func folderName(_ name: String) -> String {
        name.lowercased()
            .replacingOccurrences(of: "[^a-z0-9._]+", with: "-", options: .regularExpression)
            .trimmingCharacters(in: CharacterSet(charactersIn: ".-"))
    }

    // MARK: - Ownership

    private func merge(_ skill: InstalledSkill, lock entry: SkillLockEntry?) -> InstalledSkill {
        var skill = skill
        guard let entry else { return skill }
        let verified =
            SkillOwnershipPolicy.isCandidate(
                name: skill.name, path: skill.path, lock: entry, canonicalDirectory: canonicalDirectory)
            && SkillOwnershipPolicy.isVerified(folderHash: treeHash(skill.path), lock: entry)
        guard verified || entry.isLocal else { return skill }
        skill.lock = entry
        skill.displaySource = SkillLock.displaySource(entry, home: home)
        skill.managedBySkillsCLI = verified
        skill.removableAgents = verified ? removableAgents(name: skill.name, agents: skill.agents) : []
        return skill
    }

    /// Codex reads the canonical copy itself; Claude Code only when its own entry is a link to
    /// that copy or is absent, so removing never deletes a copy someone made by hand.
    func removableAgents(name: String, agents: [String]) -> [String] {
        let canonical = (canonicalDirectory as NSString).appendingPathComponent(name)
        let claudeHome = environment["CLAUDE_CONFIG_DIR"].flatMap { $0.isEmpty ? nil : $0 }
            ?? (home as NSString).appendingPathComponent(".claude")
        let native = (claudeHome as NSString).appendingPathComponent("skills/\(name)")
        return agents.filter { agent in
            switch agent {
            case "Codex": return true
            case "Claude Code":
                guard let attributes = try? FileManager.default.attributesOfItem(atPath: native) else {
                    return !Self.lexists(native)
                }
                guard attributes[.type] as? FileAttributeType == .typeSymbolicLink else { return false }
                return Self.realPath(native) == Self.realPath(canonical)
            default: return false
            }
        }
    }

    /// The folder's git tree id, or nil when it holds something git cannot represent.
    func treeHash(_ directory: String) -> String? {
        guard let id = treeID(directory) else { return nil }
        return GitTreeHash.hex(id)
    }

    private func treeID(_ directory: String) -> Data? {
        guard let names = try? FileManager.default.contentsOfDirectory(atPath: directory) else { return nil }
        var entries: [GitTreeHash.Entry] = []
        for name in names {
            let path = (directory as NSString).appendingPathComponent(name)
            guard let attributes = try? FileManager.default.attributesOfItem(atPath: path) else { return nil }
            switch attributes[.type] as? FileAttributeType {
            case .typeDirectory?:
                guard let id = treeID(path) else { return nil }
                entries.append(GitTreeHash.Entry(name: name, kind: .directory, id: id))
            case .typeRegular?:
                guard let data = FileManager.default.contents(atPath: path) else { return nil }
                let permissions = (attributes[.posixPermissions] as? NSNumber)?.intValue ?? 0
                entries.append(
                    GitTreeHash.Entry(
                        name: name, kind: .file(executable: permissions & 0o111 != 0),
                        id: GitTreeHash.blobID(data)))
            case .typeSymbolicLink?:
                guard let target = try? FileManager.default.destinationOfSymbolicLink(atPath: path) else {
                    return nil
                }
                entries.append(GitTreeHash.Entry(name: name, kind: .symlink, id: GitTreeHash.blobID(Data(target.utf8))))
            default:
                return nil
            }
        }
        return GitTreeHash.treeID(entries)
    }

    // MARK: - Filesystem

    func exists(_ path: String) -> Bool { FileManager.default.fileExists(atPath: path) }

    /// True for a dangling link too, which `fileExists` reports as missing.
    static func lexists(_ path: String) -> Bool {
        (try? FileManager.default.attributesOfItem(atPath: path)) != nil
    }

    static func realPath(_ path: String) -> String? {
        guard let resolved = realpath(path, nil) else { return nil }
        defer { free(resolved) }
        return String(cString: resolved)
    }
}
