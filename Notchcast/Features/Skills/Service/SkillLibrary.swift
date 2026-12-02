import Foundation

/// Installed skills and the agents on this Mac, scanned off the main actor when a screen asks.
@MainActor
@Observable
final class SkillLibrary {
    private(set) var skills: [InstalledSkill] = []
    private(set) var agents: [SkillAgent] = []
    private(set) var detectedAgents: [SkillAgent] = []
    private(set) var isScanning = false
    private(set) var hasScanned = false
    /// Nil lists every agent's skills.
    var agentFilter: String?
    /// SKILL.md read for the skill on screen; keyed by its folder, dropped when the screens close.
    private(set) var documents: [String: SkillDocument] = [:]
    private(set) var audits: [String: SkillAuditReport] = [:]

    @ObservationIgnored private var scanTask: Task<Void, Never>?
    @ObservationIgnored private var updateTask: Task<Void, Never>?
    @ObservationIgnored private var pendingDocuments: Set<String> = []
    @ObservationIgnored private var pendingAudits: Set<String> = []
    @ObservationIgnored private var generation = 0

    var installedIndex: [String: InstalledSkill] { InstalledSkillMatch.index(skills) }

    var visibleSkills: [InstalledSkill] {
        guard let agentFilter else { return skills }
        return skills.filter { $0.agents.contains(agentFilter) }
    }

    /// Agents with installed skills, and how many each has, for the agent filter.
    var agentCounts: [(agent: String, count: Int)] {
        var counts: [String: Int] = [:]
        for skill in skills {
            for agent in skill.agents { counts[agent, default: 0] += 1 }
        }
        return counts.map { ($0.key, $0.value) }.sorted { $0.agent.localizedStandardCompare($1.agent) == .orderedAscending }
    }

    /// `checkingUpdates` also asks GitHub which CLI installs have moved on upstream.
    func refresh(checkingUpdates: Bool) {
        scanTask?.cancel()
        generation += 1
        let expected = generation
        isScanning = true
        scanTask = Task { [weak self] in
            let result = await Self.scan()
            guard let self, !Task.isCancelled, expected == self.generation else { return }
            let outdated = Set(self.skills.filter(\.hasUpdate).map(\.name))
            self.skills = result.skills.map { skill in
                var skill = skill
                skill.hasUpdate = skill.managedBySkillsCLI && outdated.contains(skill.name)
                return skill
            }
            self.agents = result.agents
            self.detectedAgents = result.detected
            self.isScanning = false
            self.hasScanned = true
            if let filter = self.agentFilter, !self.skills.contains(where: { $0.agents.contains(filter) }) {
                self.agentFilter = nil
            }
            if checkingUpdates { self.checkUpdates(lock: result.lock) }
        }
    }

    func refreshIfNeeded() {
        guard !hasScanned, !isScanning else { return }
        refresh(checkingUpdates: false)
    }

    private struct ScanResult: Sendable {
        let skills: [InstalledSkill]
        let agents: [SkillAgent]
        let detected: [SkillAgent]
        let lock: [String: SkillLockEntry]
    }

    @concurrent
    private static func scan() async -> ScanResult {
        let scanner = InstalledSkillScanner()
        let agents = scanner.agents
        let lockPath = SkillLock.path(home: scanner.home, environment: scanner.environment)
        let lock = FileManager.default.contents(atPath: lockPath).map(SkillLock.parse) ?? [:]
        return ScanResult(
            skills: scanner.scan(), agents: agents, detected: scanner.detectedAgents(in: agents), lock: lock)
    }

    private func checkUpdates(lock: [String: SkillLockEntry]) {
        updateTask?.cancel()
        let token = SkillsGitHubToken.read()
        let expected = generation
        updateTask = Task { [weak self] in
            let outdated = await SkillsRegistryClient.outdatedSkills(lock: lock, gitHubToken: token)
            guard let self, !Task.isCancelled, expected == self.generation else { return }
            self.skills = self.skills.map { skill in
                var skill = skill
                skill.hasUpdate = skill.managedBySkillsCLI && outdated.contains(skill.name)
                return skill
            }
        }
    }

    /// Read once per skill per visit, off the main actor, as the detail pane first shows it.
    func loadDocument(for skill: InstalledSkill) {
        let path = skill.skillFile
        guard documents[path] == nil, pendingDocuments.insert(path).inserted else { return }
        Task { [weak self] in
            let document = await Self.readDocument(path)
            guard let self else { return }
            self.pendingDocuments.remove(path)
            self.documents[path] = document
        }
    }

    @concurrent
    private static func readDocument(_ path: String) async -> SkillDocument {
        let text = (try? String(contentsOfFile: path, encoding: .utf8)) ?? ""
        return SkillDocument(text)
    }

    func loadAudits(for skill: RegistrySkill) {
        guard audits[skill.id] == nil, pendingAudits.insert(skill.id).inserted else { return }
        Task { [weak self] in
            let report = await SkillsRegistryClient.audits(for: skill)
            guard let self else { return }
            self.pendingAudits.remove(skill.id)
            self.audits[skill.id] = report
        }
    }

    func isLoadingAudits(for skill: RegistrySkill) -> Bool { pendingAudits.contains(skill.id) }

    /// The screens closed: keep the list for the next visit, drop what was read for one skill.
    func releaseDetails() {
        documents = [:]
        audits = [:]
        pendingDocuments = []
        pendingAudits = []
        agentFilter = nil
    }
}
