import Foundation

/// One entry of the Skills CLI's global `.skill-lock.json`: where a skill came from and when.
struct SkillLockEntry: Equatable, Sendable {
    let source: String
    let sourceType: String
    let sourceURL: String?
    let ref: String?
    let skillPath: String?
    let skillFolderHash: String?
    let installedAt: String?
    let updatedAt: String?

    var isLocal: Bool { sourceType == "local" }
    var isGitHub: Bool { sourceType == "github" }
}

enum SkillLock {
    /// `$XDG_STATE_HOME/skills/.skill-lock.json` when set, as the CLI writes it.
    static func path(home: String, environment: [String: String]) -> String {
        if let state = environment["XDG_STATE_HOME"], !state.isEmpty {
            return (state as NSString).appendingPathComponent("skills/.skill-lock.json")
        }
        return (home as NSString).appendingPathComponent(".agents/.skill-lock.json")
    }

    /// An entry missing its source, type or (for a non-local one) skill path is dropped, so it can
    /// never authorize an update or a removal.
    static func parse(_ data: Data) -> [String: SkillLockEntry] {
        guard let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
            let skills = object["skills"] as? [String: Any]
        else { return [:] }
        var entries: [String: SkillLockEntry] = [:]
        for (name, value) in skills {
            guard let fields = value as? [String: Any], let source = fields["source"] as? String,
                let sourceType = fields["sourceType"] as? String
            else { continue }
            let skillPath = fields["skillPath"] as? String
            guard skillPath != nil || (sourceType == "local" && fields["skillPath"] == nil) else {
                continue
            }
            entries[name] = SkillLockEntry(
                source: source, sourceType: sourceType, sourceURL: fields["sourceUrl"] as? String,
                ref: fields["ref"] as? String, skillPath: skillPath,
                skillFolderHash: fields["skillFolderHash"] as? String,
                installedAt: fields["installedAt"] as? String, updatedAt: fields["updatedAt"] as? String)
        }
        return entries
    }

    /// A local source reads from `~`, never offered as a link; a remote URL loses `.git`.
    static func displaySource(_ entry: SkillLockEntry, home: String) -> String {
        guard entry.isLocal else { return entry.source }
        let standardHome = (home as NSString).standardizingPath
        let source = (entry.source as NSString).standardizingPath
        if source == standardHome { return "~" }
        if source.hasPrefix(standardHome + "/") { return "~" + source.dropFirst(standardHome.count) }
        return entry.source
    }

    static func repositoryURL(_ entry: SkillLockEntry) -> URL? {
        guard !entry.isLocal, let raw = entry.sourceURL else { return nil }
        return URL(string: raw.hasSuffix(".git") ? String(raw.dropLast(4)) : raw)
    }
}
