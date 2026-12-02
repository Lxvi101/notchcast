import Foundation

/// One skill the skills.sh registry lists; `source` is its GitHub `owner/repo`.
struct RegistrySkill: Equatable, Hashable, Sendable, Identifiable {
    let id: String
    let skillId: String
    let name: String
    let installs: Int
    let source: String

    static let siteURL = URL(string: "https://skills.sh")!

    var owner: String {
        let owner = source.split(separator: "/").first.map(String.init) ?? ""
        return owner.isEmpty ? String(localized: "unknown") : owner
    }

    var pageURL: URL {
        Self.siteURL.appendingPathComponent(source).appendingPathComponent(skillId)
    }

    var repositoryURL: URL? { URL(string: "https://github.com/" + source) }

    /// What a reader pastes into a terminal; the app itself installs through the same CLI.
    var installCommand: String { "npx skills add \(source)@\(skillId)" }

    /// The remote twin of an installed GitHub skill, for its page, audits and contents.
    init(installedName name: String, source: String) {
        self.init(id: source + "/" + name, skillId: name, name: name, installs: 0, source: source)
    }

    init(id: String, skillId: String, name: String, installs: Int, source: String) {
        self.id = id
        self.skillId = skillId
        self.name = name
        self.installs = installs
        self.source = source
    }
}

enum SkillRegistry {
    static let resultLimit = 50
    /// Below this the registry answers too broadly to be worth a request.
    static let minimumQueryLength = 2

    static func searchURL(query: String, limit: Int = resultLimit) -> URL? {
        var components = URLComponents(string: "https://skills.sh/api/search")
        components?.queryItems = [
            URLQueryItem(name: "q", value: query), URLQueryItem(name: "limit", value: String(limit))
        ]
        return components?.url
    }

    struct DecodeError: Error, Equatable {}

    /// Entries missing a field are skipped rather than failing the page; repeats keep the first.
    static func decodeSearch(_ data: Data) throws(DecodeError) -> [RegistrySkill] {
        guard let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
            let entries = object["skills"] as? [Any]
        else { throw DecodeError() }
        var seen = Set<String>()
        return entries.compactMap { entry -> RegistrySkill? in
            guard let fields = entry as? [String: Any], let id = fields["id"] as? String,
                let skillId = fields["skillId"] as? String, let source = fields["source"] as? String,
                seen.insert(id).inserted
            else { return nil }
            let installs = (fields["installs"] as? NSNumber)?.intValue ?? 0
            return RegistrySkill(
                id: id, skillId: skillId, name: (fields["name"] as? String) ?? skillId,
                installs: installs, source: source)
        }
    }

    /// Owners with their result counts, alphabetical, for the owner filter.
    static func ownerCounts(_ skills: [RegistrySkill]) -> [(owner: String, count: Int)] {
        var counts: [String: Int] = [:]
        for skill in skills { counts[skill.owner, default: 0] += 1 }
        return counts.map { ($0.key, $0.value) }.sorted {
            $0.owner.localizedStandardCompare($1.owner) == .orderedAscending
        }
    }

    /// `1.2K`, `3.4M`: the registry's own compact style, the same in every language.
    static func formatCount(_ count: Int) -> String {
        func scaled(_ divisor: Double, _ suffix: String) -> String {
            String(format: "%.1f%@", Double(count) / divisor, suffix)
        }
        if count >= 1_000_000_000 { return scaled(1_000_000_000, "B") }
        if count >= 1_000_000 { return scaled(1_000_000, "M") }
        if count >= 1_000 { return scaled(1_000, "K") }
        return String(count)
    }
}
