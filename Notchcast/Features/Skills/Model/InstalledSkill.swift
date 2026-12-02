import Foundation

/// A skill installed globally for one or more agents, as the Skills CLI would list it.
struct InstalledSkill: Equatable, Sendable, Identifiable {
    let name: String
    /// Where it was found first: the canonical copy when there is one.
    let path: String
    /// Display names, in the CLI's agent order.
    let agents: [String]
    /// Every folder or link it was found at; a plain removal sends each to the Trash.
    let locations: [String]
    let description: String?
    var lock: SkillLockEntry?
    var displaySource: String?
    /// The canonical copy still hashes to what the CLI recorded, so the CLI may change it.
    var managedBySkillsCLI = false
    /// The verified installs the CLI can remove without touching another agent's copy.
    var removableAgents: [String] = []
    var hasUpdate = false

    var id: String { name }

    var skillFile: String { (path as NSString).appendingPathComponent("SKILL.md") }

    /// A local-path install whose lock entry is shown as recorded, never trusted for changes.
    var isRecordedLocal: Bool { lock?.isLocal == true && !managedBySkillsCLI }

    /// The `owner/repo` of a GitHub install with no pinned ref: the only kind skills.sh pages.
    var gitHubSource: String? {
        guard let lock, lock.isGitHub, lock.ref == nil, let displaySource else { return nil }
        return displaySource
    }

    var registrySkill: RegistrySkill? {
        gitHubSource.map { RegistrySkill(installedName: name, source: $0) }
    }

    var repositoryURL: URL? { lock.flatMap(SkillLock.repositoryURL) }
}

/// Which installs the Skills CLI may change. Pure: the folder hash is computed by the caller.
enum SkillOwnershipPolicy {
    private static let cliNamePattern = #"^[a-z0-9]+(?:-[a-z0-9]+)*$"#

    /// A CLI-made GitHub install, at its canonical path, whose recorded hash is a full git id.
    static func isCandidate(
        name: String, path: String, lock: SkillLockEntry?, canonicalDirectory: String
    ) -> Bool {
        guard name.range(of: cliNamePattern, options: .regularExpression) != nil,
            let lock, lock.isGitHub, let hash = lock.skillFolderHash,
            hash.range(of: "^[0-9a-fA-F]{40}$", options: .regularExpression) != nil
        else { return false }
        let canonical = (canonicalDirectory as NSString).appendingPathComponent(name)
        return (path as NSString).standardizingPath == (canonical as NSString).standardizingPath
    }

    static func isVerified(folderHash: String?, lock: SkillLockEntry?) -> Bool {
        guard let folderHash, let recorded = lock?.skillFolderHash else { return false }
        return folderHash.lowercased() == recorded.lowercased()
    }
}

/// How a registry result relates to what is installed under the same name.
enum InstalledSkillMatch: Equatable, Sendable {
    case none
    case exact(agents: [String], source: String)
    /// Installed under this name from somewhere else; installing would replace it.
    case conflict(agents: [String], source: String?)

    var agents: [String] {
        switch self {
        case .none: []
        case .exact(let agents, _), .conflict(let agents, _): agents
        }
    }

    var isConflict: Bool {
        if case .conflict = self { return true }
        return false
    }

    static func match(_ skill: RegistrySkill, installedByName: [String: InstalledSkill]) -> Self {
        guard let installed = installedByName[normalizedName(skill.skillId)] else { return .none }
        let source = installed.lock?.source
        guard let installedSource = normalizedGitHubSource(source) else {
            return .conflict(agents: installed.agents, source: installed.displaySource ?? source)
        }
        if normalizedGitHubSource(skill.source) == installedSource {
            return .exact(agents: installed.agents, source: source ?? skill.source)
        }
        return .conflict(agents: installed.agents, source: installed.displaySource ?? source)
    }

    static func index(_ skills: [InstalledSkill]) -> [String: InstalledSkill] {
        Dictionary(skills.map { (normalizedName($0.name), $0) }, uniquingKeysWith: { first, _ in first })
    }

    static func normalizedName(_ name: String) -> String {
        name.trimmingCharacters(in: .whitespaces).lowercased()
    }

    /// `owner/repo` from a bare pair, an https URL or an ssh remote, lowercased.
    static func normalizedGitHubSource(_ source: String?) -> String? {
        guard var text = source?.trimmingCharacters(in: .whitespaces), !text.isEmpty else { return nil }
        if text.hasSuffix(".git") { text.removeLast(4) }
        for prefix in ["https://github.com/", "http://github.com/", "git@github.com:"]
        where text.lowercased().hasPrefix(prefix) {
            text = String(text.dropFirst(prefix.count))
        }
        text = text.trimmingCharacters(in: CharacterSet(charactersIn: "/"))
        return text.isEmpty ? nil : text.lowercased()
    }
}

/// Which CLI installs have a newer upstream tree, answered from GitHub's tree listing rather than
/// `skills check`, which reinstalls outdated skills as a side effect.
enum SkillUpdatePolicy {
    struct Candidate: Equatable, Sendable {
        let name: String
        let folder: String
        let recordedHash: String
    }

    /// Per `owner/repo`, the skills worth asking about.
    static func candidates(_ lock: [String: SkillLockEntry]) -> [String: [Candidate]] {
        var byRepository: [String: [Candidate]] = [:]
        for (name, entry) in lock.sorted(by: { $0.key < $1.key }) {
            guard entry.isGitHub, let hash = entry.skillFolderHash, !hash.isEmpty,
                let skillPath = entry.skillPath
            else { continue }
            var folder = skillPath
            if folder.hasSuffix("SKILL.md") { folder.removeLast("SKILL.md".count) }
            if folder.hasSuffix("/") { folder.removeLast() }
            byRepository[entry.source, default: []].append(
                Candidate(name: name, folder: folder, recordedHash: hash))
        }
        return byRepository
    }

    /// `trees` maps each folder path to its tree id; an empty folder is the repository root.
    static func outdated(
        _ candidates: [Candidate], rootTree: String, trees: [String: String]
    ) -> [String] {
        candidates.compactMap { candidate in
            let upstream = candidate.folder.isEmpty ? rootTree : trees[candidate.folder]
            guard let upstream, upstream.lowercased() != candidate.recordedHash.lowercased() else {
                return nil
            }
            return candidate.name
        }
    }

    /// GitHub's recursive tree: the root id, and every folder's id; nil when truncated or invalid.
    static func parseTree(_ data: Data) -> (root: String, trees: [String: String])? {
        guard let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
            let root = object["sha"] as? String, let entries = object["tree"] as? [[String: Any]],
            (object["truncated"] as? Bool) != true
        else { return nil }
        var trees: [String: String] = [:]
        for entry in entries where entry["type"] as? String == "tree" {
            if let path = entry["path"] as? String, let sha = entry["sha"] as? String { trees[path] = sha }
        }
        return (root, trees)
    }
}
