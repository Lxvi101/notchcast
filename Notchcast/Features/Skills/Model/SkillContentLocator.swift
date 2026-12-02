import Foundation

/// Where in its GitHub repository a registry skill's SKILL.md is likely to be.
enum SkillContentLocator {
    /// skills.sh names a skill after its folder; some repositories prefix folders with the owner.
    static func candidateFolderNames(_ skill: RegistrySkill) -> [String] {
        let owner = skill.source.split(separator: "/").first.map(String.init) ?? ""
        let prefix = (owner.split(separator: "-").first.map(String.init) ?? "") + "-"
        let unprefixed =
            skill.skillId.hasPrefix(prefix) ? String(skill.skillId.dropFirst(prefix.count)) : skill.skillId
        var seen = Set<String>()
        return [skill.skillId, unprefixed, skill.name].filter { !$0.isEmpty && seen.insert($0).inserted }
    }

    /// The common flat layouts, fetched raw so the usual case spends no GitHub API quota.
    static func flatURLs(_ skill: RegistrySkill) -> [URL] {
        let paths = candidateFolderNames(skill).flatMap { ["skills/\($0)/SKILL.md", "\($0)/SKILL.md"] }
        return ["main", "master"].flatMap { branch in
            paths.compactMap { URL(string: "https://raw.githubusercontent.com/\(skill.source)/\(branch)/\($0)") }
        }
    }

    static func treeURL(source: String) -> URL? {
        URL(string: "https://api.github.com/repos/\(source)/git/trees/HEAD?recursive=1")
    }

    /// Every SKILL.md blob in a recursive tree listing, as path and blob API URL.
    static func skillFiles(inTree data: Data) -> [(path: String, url: URL)] {
        guard let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
            let entries = object["tree"] as? [[String: Any]]
        else { return [] }
        return entries.compactMap { entry in
            guard entry["type"] as? String == "blob", let path = entry["path"] as? String,
                path == "SKILL.md" || path.hasSuffix("/SKILL.md"),
                let url = (entry["url"] as? String).flatMap(URL.init(string:))
            else { return nil }
            return (path, url)
        }
    }

    /// The best SKILL.md for the skill: a visible, shallow folder named after it first. A root
    /// SKILL.md counts only when it is the repository's only one.
    static func bestMatch(_ skill: RegistrySkill, among files: [(path: String, url: URL)]) -> URL? {
        func segments(_ path: String) -> [Substring] { path.split(separator: "/") }
        for name in candidateFolderNames(skill) {
            let matches = files.filter { file in
                let parts = segments(file.path)
                return parts.count >= 2 && parts[parts.count - 2] == name
            }
            let best = matches.min { lhs, rhs in
                let lhsHidden = segments(lhs.path).contains { $0.hasPrefix(".") }
                let rhsHidden = segments(rhs.path).contains { $0.hasPrefix(".") }
                if lhsHidden != rhsHidden { return !lhsHidden }
                let lhsDepth = segments(lhs.path).count
                let rhsDepth = segments(rhs.path).count
                if lhsDepth != rhsDepth { return lhsDepth < rhsDepth }
                return lhs.path < rhs.path
            }
            if let best { return best.url }
        }
        if files.count == 1, files[0].path == "SKILL.md" { return files[0].url }
        return nil
    }

    /// A blob API response's content, which GitHub base64-encodes with line breaks.
    static func decodeBlob(_ data: Data) -> String? {
        guard let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
            let content = object["content"] as? String
        else { return nil }
        guard object["encoding"] as? String == "base64" else { return content }
        let compact = content.filter { !$0.isWhitespace }
        return Data(base64Encoded: compact).flatMap { String(data: $0, encoding: .utf8) }
    }
}

/// Stars and last push for a skill's repository; `rateLimited` when GitHub refused the ask.
struct SkillRepositoryStats: Equatable, Sendable {
    var stars: Int?
    var pushedAt: Date?
    var rateLimited = false

    static func url(source: String) -> URL? { URL(string: "https://api.github.com/repos/\(source)") }

    static func parse(_ data: Data) -> Self? {
        guard let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            return nil
        }
        let pushed = (object["pushed_at"] as? String).flatMap { try? Date.ISO8601FormatStyle().parse($0) }
        return SkillRepositoryStats(stars: (object["stargazers_count"] as? NSNumber)?.intValue, pushedAt: pushed)
    }
}
