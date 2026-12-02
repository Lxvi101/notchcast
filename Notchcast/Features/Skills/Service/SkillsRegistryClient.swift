import Foundation

/// Every network read Skills makes: the skills.sh registry and audits, and GitHub for contents,
/// stats and update checks. Nothing here is cached on disk.
enum SkillsRegistryClient {
    struct Failure: Error, Equatable, Sendable {
        let message: String
    }

    /// Cacheless, never `URLSession.shared`, so no response outlives the process.
    private nonisolated static let session: URLSession = {
        let config = URLSessionConfiguration.ephemeral
        config.urlCache = nil
        config.timeoutIntervalForRequest = 20
        return URLSession(configuration: config)
    }()

    private static func get(_ url: URL, gitHubToken: String? = nil, timeout: TimeInterval = 20)
        async throws -> (Data, HTTPURLResponse)
    {
        var request = URLRequest(url: url, timeoutInterval: timeout)
        if url.host == "api.github.com" {
            request.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
            if let gitHubToken, !gitHubToken.isEmpty {
                request.setValue("Bearer \(gitHubToken)", forHTTPHeaderField: "Authorization")
            }
        }
        let (data, response) = try await session.data(for: request)
        guard let http = response as? HTTPURLResponse else { throw Failure(message: "No HTTP response") }
        return (data, http)
    }

    @concurrent
    static func search(_ query: String) async throws -> [RegistrySkill] {
        guard let url = SkillRegistry.searchURL(query: query) else { return [] }
        let (data, response) = try await get(url)
        guard response.statusCode == 200 else {
            throw Failure(message: String(localized: "The registry answered HTTP \(response.statusCode)."))
        }
        do {
            return try SkillRegistry.decodeSearch(data)
        } catch {
            throw Failure(message: String(localized: "The registry's answer could not be read."))
        }
    }

    /// Never throws: a failure is itself a result, which the install confirmation warns about.
    @concurrent
    static func audits(for skill: RegistrySkill) async -> SkillAuditReport {
        guard let url = SkillAuditParser.apiURL(for: skill) else {
            return .fetchFailed(String(localized: "The skill's address is invalid."))
        }
        do {
            let (data, response) = try await get(url, timeout: 10)
            guard response.statusCode == 200 else { return .fetchFailed("HTTP \(response.statusCode)") }
            return SkillAuditParser.parse(data, skill: skill)
        } catch is CancellationError {
            return .fetchFailed(String(localized: "Cancelled"))
        } catch {
            return .fetchFailed(error.localizedDescription)
        }
    }

    /// Raw flat layouts first, which cost no API quota, then the repository's tree.
    @concurrent
    static func skillContent(_ skill: RegistrySkill, gitHubToken: String?) async -> String? {
        let flat = await withTaskGroup(of: String?.self) { group in
            for url in SkillContentLocator.flatURLs(skill) {
                group.addTask {
                    guard let (data, response) = try? await get(url), response.statusCode == 200,
                        response.mimeType?.contains("html") != true
                    else { return nil }
                    return String(data: data, encoding: .utf8)
                }
            }
            for await text in group where text != nil {
                group.cancelAll()
                return text
            }
            return nil
        }
        if let flat { return flat }
        guard let treeURL = SkillContentLocator.treeURL(source: skill.source),
            let (tree, response) = try? await get(treeURL, gitHubToken: gitHubToken), response.statusCode == 200,
            let blobURL = SkillContentLocator.bestMatch(skill, among: SkillContentLocator.skillFiles(inTree: tree)),
            let (blob, blobResponse) = try? await get(blobURL, gitHubToken: gitHubToken),
            blobResponse.statusCode == 200
        else { return nil }
        return SkillContentLocator.decodeBlob(blob)
    }

    @concurrent
    static func repositoryStats(source: String, gitHubToken: String?) async -> SkillRepositoryStats? {
        guard let url = SkillRepositoryStats.url(source: source),
            let (data, response) = try? await get(url, gitHubToken: gitHubToken)
        else { return nil }
        if response.statusCode == 403 || response.statusCode == 429 {
            return SkillRepositoryStats(rateLimited: true)
        }
        return response.statusCode == 200 ? SkillRepositoryStats.parse(data) : nil
    }

    /// The names of CLI installs whose upstream folder has moved on; empty on any failure.
    @concurrent
    static func outdatedSkills(lock: [String: SkillLockEntry], gitHubToken: String?) async -> Set<String> {
        let byRepository = SkillUpdatePolicy.candidates(lock)
        return await withTaskGroup(of: [String].self) { group in
            for (source, candidates) in byRepository {
                group.addTask {
                    let parts = source.split(separator: "/")
                    guard parts.count == 2 else { return [] }
                    for branch in ["main", "master"] {
                        guard
                            let url = URL(
                                string: "https://api.github.com/repos/\(parts[0])/\(parts[1])/git/trees/\(branch)?recursive=1"),
                            let (data, response) = try? await get(url, gitHubToken: gitHubToken)
                        else { return [] }
                        if response.statusCode == 403 || response.statusCode == 429 { return [] }
                        guard response.statusCode == 200 else { continue }
                        guard let tree = SkillUpdatePolicy.parseTree(data) else { return [] }
                        return SkillUpdatePolicy.outdated(candidates, rootTree: tree.root, trees: tree.trees)
                    }
                    return []
                }
            }
            var outdated = Set<String>()
            for await names in group { outdated.formUnion(names) }
            return outdated
        }
    }
}
