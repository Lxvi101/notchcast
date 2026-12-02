import Foundation

/// The registry skill whose page is open: its SKILL.md from GitHub and its repository's stats.
@MainActor
@Observable
final class SkillDetailSession {
    private(set) var skill: RegistrySkill?
    private(set) var document: SkillDocument?
    private(set) var isLoadingContent = false
    private(set) var stats: SkillRepositoryStats?

    @ObservationIgnored private var tasks: [Task<Void, Never>] = []
    /// Contents fetched this visit, so going back and forth between results costs nothing.
    @ObservationIgnored private var contentCache: [String: SkillDocument?] = [:]

    func open(_ skill: RegistrySkill) {
        cancel()
        self.skill = skill
        stats = nil
        if let cached = contentCache[skill.id] {
            document = cached
            isLoadingContent = false
        } else {
            document = nil
            isLoadingContent = true
        }
        let token = SkillsGitHubToken.read()
        if contentCache[skill.id] == nil {
            tasks.append(
                Task { [weak self] in
                    let text = await SkillsRegistryClient.skillContent(skill, gitHubToken: token)
                    guard let self, !Task.isCancelled, self.skill == skill else { return }
                    let document = text.map(SkillDocument.init)
                    self.contentCache[skill.id] = document
                    self.document = document
                    self.isLoadingContent = false
                })
        }
        tasks.append(
            Task { [weak self] in
                let stats = await SkillsRegistryClient.repositoryStats(source: skill.source, gitHubToken: token)
                guard let self, !Task.isCancelled, self.skill == skill else { return }
                self.stats = stats
            })
    }

    /// The full SKILL.md for a copy, from the cache when this skill was already opened.
    func content(for skill: RegistrySkill) async -> String? {
        if let cached = contentCache[skill.id] { return cached?.raw }
        let text = await SkillsRegistryClient.skillContent(skill, gitHubToken: SkillsGitHubToken.read())
        contentCache[skill.id] = text.map(SkillDocument.init)
        return text
    }

    func release() {
        cancel()
        skill = nil
        document = nil
        stats = nil
        isLoadingContent = false
        contentCache = [:]
    }

    private func cancel() {
        tasks.forEach { $0.cancel() }
        tasks = []
    }
}
