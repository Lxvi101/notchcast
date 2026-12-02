import Foundation

/// Claude Code and Codex plugins, read from their registries whenever Manage Plugins opens.
@MainActor
@Observable
final class AgentPluginsSession {
    private(set) var listing = AgentPluginListing()
    private(set) var isScanning = false
    private(set) var hasScanned = false
    var hostFilter: AgentPlugin.Host?

    @ObservationIgnored private var task: Task<Void, Never>?

    var visiblePlugins: [AgentPlugin] {
        listing.plugins.filter { hostFilter == nil || $0.host == hostFilter }
    }

    func refresh() {
        task?.cancel()
        isScanning = true
        task = Task { [weak self] in
            let listing = await Self.scan()
            guard let self, !Task.isCancelled else { return }
            self.listing = listing
            self.isScanning = false
            self.hasScanned = true
        }
    }

    @concurrent
    private static func scan() async -> AgentPluginListing {
        AgentPluginScanner().scan()
    }

    func release() {
        task?.cancel()
        task = nil
        listing = AgentPluginListing()
        isScanning = false
        hasScanned = false
        hostFilter = nil
    }
}

/// The folder typed into Inspect Agent Package, inspected a moment after typing pauses.
@MainActor
@Observable
final class AgentPackageSession {
    enum Outcome: Equatable {
        case inspected(AgentPackageInspection)
        case failed(String)
    }

    private(set) var path = ""
    private(set) var outcome: Outcome?
    private(set) var isInspecting = false

    @ObservationIgnored private var task: Task<Void, Never>?
    private static let debounce = Duration.milliseconds(250)

    var inspection: AgentPackageInspection? {
        if case .inspected(let inspection)? = outcome { return inspection }
        return nil
    }

    func pathChanged(_ text: String, immediately: Bool = false) {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        task?.cancel()
        path = trimmed
        guard !trimmed.isEmpty else {
            outcome = nil
            isInspecting = false
            return
        }
        isInspecting = true
        task = Task { [weak self] in
            if !immediately {
                try? await Task.sleep(for: Self.debounce)
                guard !Task.isCancelled else { return }
            }
            let outcome = await Self.inspect(trimmed)
            guard let self, !Task.isCancelled, self.path == trimmed else { return }
            self.outcome = outcome
            self.isInspecting = false
        }
    }

    @concurrent
    private static func inspect(_ path: String) async -> Outcome {
        do {
            return .inspected(try AgentPackageInspector().inspect(path))
        } catch {
            return .failed(error.message)
        }
    }

    func release() {
        task?.cancel()
        task = nil
        path = ""
        outcome = nil
        isInspecting = false
    }
}

/// The skill being installed and the agents ticked for it, while the picker is open.
@MainActor
@Observable
final class SkillInstallSession {
    private(set) var skill: RegistrySkill?
    private(set) var match = InstalledSkillMatch.none
    var selected: Set<String> = []

    /// Default agents are ticked when they are free to choose; `available` is the picker's list.
    func begin(_ skill: RegistrySkill, match: InstalledSkillMatch, defaults: [String], available: [String]) {
        self.skill = skill
        self.match = match
        let wanted = Set(defaults.map { $0.lowercased() })
        let locked = Set(match.agents)
        selected = Set(available.filter { wanted.contains($0.lowercased()) && !locked.contains($0) })
    }

    /// Already installed under this source, or about to be replaced: shown ticked, not toggled.
    var locked: Set<String> { Set(match.agents) }

    var isReplacing: Bool { match.isConflict }

    /// A replacement always includes the agents holding the copy it replaces.
    var chosenAgents: [String] {
        let replaced = isReplacing ? match.agents : []
        return replaced + selected.subtracting(replaced).sorted()
    }

    func toggle(_ agent: String) {
        guard !locked.contains(agent) else { return }
        if selected.contains(agent) { selected.remove(agent) } else { selected.insert(agent) }
    }

    func release() {
        skill = nil
        match = .none
        selected = []
    }
}
