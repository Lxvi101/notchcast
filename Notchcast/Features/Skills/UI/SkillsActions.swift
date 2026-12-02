import Foundation

/// The ⌘K rows Skills screens share, so a registry skill offers the same actions everywhere.
@MainActor
enum SkillsActions {
    static func install(
        _ skill: RegistrySkill, match: InstalledSkillMatch, coordinator: SkillsCoordinator, shortcut: String?
    ) -> PopoverMenuItem {
        PopoverMenuItem(
            title: match.isConflict ? String(localized: "Replace Installed Skill") : String(localized: "Install Skill"),
            systemImage: match.isConflict ? "exclamationmark.triangle" : "arrow.down.circle", shortcut: shortcut,
            isDestructive: match.isConflict
        ) { coordinator.beginInstall(skill) }
    }

    static func registryItems(_ skill: RegistrySkill, coordinator: SkillsCoordinator) -> [PopoverMenuItem] {
        [
            PopoverMenuItem(
                title: String(localized: "Copy Skill Contents"), systemImage: "doc.on.doc", startsSection: true,
                shortcut: "⇧⌘C"
            ) { coordinator.copyContents(of: skill) },
            PopoverMenuItem(title: String(localized: "Copy Install Command"), systemImage: "terminal") {
                coordinator.copy(skill.installCommand, confirmation: String(localized: "Copied install command"))
            },
            PopoverMenuItem(
                title: String(localized: "Open on skills.sh"), systemImage: "globe", startsSection: true,
                shortcut: "⌘O"
            ) { coordinator.open(skill.pageURL) },
            PopoverMenuItem(title: String(localized: "Open Repository"), systemImage: "chevron.left.forwardslash.chevron.right") {
                coordinator.open(skill.repositoryURL)
            }
        ]
    }

    static func audits(_ report: SkillAuditReport?, coordinator: SkillsCoordinator) -> [PopoverMenuItem] {
        let openable = (report?.audits ?? []).filter { $0.url != nil }
        return openable.enumerated().map { index, audit in
            PopoverMenuItem(
                title: String(localized: "Open \(audit.displayName) Audit"), systemImage: "checkmark.shield",
                sectionTitle: index == 0 ? String(localized: "Security Audits") : nil, startsSection: index == 0
            ) { coordinator.open(audit.url) }
        }
    }

    static func ownerFilter(session: SkillSearchSession) -> [PopoverMenuItem] {
        let owners = session.owners
        guard owners.count > 1 || session.ownerFilter != nil else { return [] }
        let all = PopoverMenuItem(
            title: String(localized: "All Owners"),
            systemImage: session.ownerFilter == nil ? "checkmark" : "person.2",
            sectionTitle: String(localized: "Filter by Owner"), startsSection: true
        ) { session.ownerFilter = nil }
        return [all]
            + owners.map { entry in
                PopoverMenuItem(
                    title: "\(entry.owner) (\(entry.count))",
                    systemImage: session.ownerFilter == entry.owner ? "checkmark" : "person"
                ) { session.ownerFilter = entry.owner }
            }
    }

    static func agentFilter(library: SkillLibrary) -> [PopoverMenuItem] {
        let agents = library.agentCounts
        guard !agents.isEmpty else { return [] }
        let all = PopoverMenuItem(
            title: String(localized: "All Agents (\(library.skills.count))"),
            systemImage: library.agentFilter == nil ? "checkmark" : "cpu",
            sectionTitle: String(localized: "Filter by Agent"), startsSection: true
        ) { library.agentFilter = nil }
        return [all]
            + agents.map { entry in
                PopoverMenuItem(
                    title: "\(entry.agent) (\(entry.count))",
                    systemImage: library.agentFilter == entry.agent ? "checkmark" : "cpu"
                ) { library.agentFilter = entry.agent }
            }
    }

    static func hostFilter(session: AgentPluginsSession) -> [PopoverMenuItem] {
        let all = PopoverMenuItem(
            title: String(localized: "All Hosts"), systemImage: session.hostFilter == nil ? "checkmark" : "shippingbox",
            sectionTitle: String(localized: "Filter by Host"), startsSection: true
        ) { session.hostFilter = nil }
        return [all]
            + AgentPlugin.Host.allCases.map { host in
                PopoverMenuItem(title: host.title, systemImage: session.hostFilter == host ? "checkmark" : "shippingbox") {
                    session.hostFilter = host
                }
            }
    }
}
