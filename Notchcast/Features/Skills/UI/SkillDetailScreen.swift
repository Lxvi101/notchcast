import SwiftUI

/// One registry skill's page: its SKILL.md, install status, stats, links and security audits.
struct SkillDetailScreen: PaletteScreen {
    let coordinator: SkillsCoordinator

    private var skill: RegistrySkill? { coordinator.detail.skill }

    var rows: [RegistrySkill] { skill.map { [$0] } ?? [] }

    var primaryActionTitle: String {
        guard let skill else { return String(localized: "Install Skill") }
        return coordinator.match(for: skill).isConflict
            ? String(localized: "Replace Installed Skill") : String(localized: "Install Skill")
    }

    func activate(at selection: Int) {
        guard let skill else { return }
        coordinator.beginInstall(skill)
    }

    func secondary(at selection: Int) -> Bool {
        guard let skill else { return false }
        copyContents(skill)
        return true
    }

    func perform(_ shortcut: PaletteShortcut, at selection: Int) -> Bool {
        guard let skill else { return false }
        switch shortcut {
        case .copyFile: copyContents(skill)
        case .openInApp: coordinator.open(skill.pageURL)
        default: return false
        }
        return true
    }

    /// What is on screen is what is copied, without a second fetch.
    private func copyContents(_ skill: RegistrySkill) {
        if let raw = coordinator.detail.document?.raw {
            coordinator.copy(raw, confirmation: String(localized: "Copied skill contents"))
        } else {
            coordinator.copyContents(of: skill)
        }
    }

    func actions(at selection: Int) -> PopoverMenuContent? {
        guard let skill else { return nil }
        let match = coordinator.match(for: skill)
        var items = [SkillsActions.install(skill, match: match, coordinator: coordinator, shortcut: "↵")]
        items += SkillsActions.registryItems(skill, coordinator: coordinator)
        items += SkillsActions.audits(coordinator.library.audits[skill.id], coordinator: coordinator)
        return PopoverMenuContent(header: skill.name, items: items)
    }

    func body(selection: Int, scroll: ScrollIntent) -> AnyView {
        guard let skill else { return AnyView(EmptyResults(text: String(localized: "No skill selected"))) }
        let detail = coordinator.detail
        return AnyView(
            SkillDetailLayout(
                markdown: detail.document?.body, placeholder: placeholder(skill),
                isLoading: detail.isLoadingContent
            ) {
                SkillsInfoPanel(groups: infoGroups(skill))
            })
    }

    private func placeholder(_ skill: RegistrySkill) -> String {
        String(localized: "No SKILL.md was found in \(skill.source).") + "\n\n" + skill.installCommand
    }

    private func infoGroups(_ skill: RegistrySkill) -> [[SkillsInfoRow]] {
        let document = coordinator.detail.document
        let stats = coordinator.detail.stats
        var installation: [SkillsInfoRow] = []
        let match = coordinator.match(for: skill)
        switch match {
        case .none: break
        case .exact:
            installation.append(
                SkillsInfoRow(
                    label: String(localized: "Installation"), value: String(localized: "Installed"),
                    tone: Theme.Colors.success))
        case .conflict(_, let source):
            installation.append(
                SkillsInfoRow(
                    label: String(localized: "Installation"), value: String(localized: "Different source"),
                    tone: Theme.Colors.warning))
            installation.append(
                SkillsInfoRow(
                    label: String(localized: "Installed Source"), value: source ?? String(localized: "Unknown source")))
        }
        if !match.agents.isEmpty {
            installation.append(
                SkillsInfoRow(label: String(localized: "Agents"), value: match.agents.formatted(.list(type: .and))))
        }
        var metadata: [SkillsInfoRow] = []
        if let description = document?.description {
            metadata.append(SkillsInfoRow(label: String(localized: "Description"), value: description))
        }
        if let license = document?.license {
            metadata.append(SkillsInfoRow(label: String(localized: "License"), value: license))
        }
        if let compatibility = document?.compatibility {
            metadata.append(SkillsInfoRow(label: String(localized: "Compatibility"), value: compatibility))
        }
        if let tools = document?.allowedTools, !tools.isEmpty {
            metadata.append(SkillsInfoRow(label: String(localized: "Allowed Tools"), value: tools.joined(separator: ", ")))
        }
        var statistics = [
            SkillsInfoRow(label: String(localized: "Installs"), value: SkillRegistry.formatCount(skill.installs))
        ]
        if stats?.rateLimited == true {
            statistics.append(
                SkillsInfoRow(label: String(localized: "GitHub Stars"), value: String(localized: "Rate limited")))
        } else {
            if let stars = stats?.stars {
                statistics.append(
                    SkillsInfoRow(label: String(localized: "GitHub Stars"), value: SkillRegistry.formatCount(stars)))
            }
            if let pushed = stats?.pushedAt {
                statistics.append(
                    SkillsInfoRow(
                        label: String(localized: "Repository Activity"),
                        value: pushed.formatted(.relative(presentation: .named))))
            }
        }
        let links = [
            SkillsInfoRow(label: "skills.sh", value: "\(skill.source)/\(skill.skillId)", url: skill.pageURL),
            SkillsInfoRow(label: String(localized: "Repository"), value: skill.source, url: skill.repositoryURL)
        ]
        let audits = SkillAuditRows.rows(
            coordinator.library.audits[skill.id], isLoading: coordinator.library.isLoadingAudits(for: skill))
        let command = [SkillsInfoRow(label: String(localized: "Install Command"), value: skill.installCommand)]
        return [installation, metadata, statistics, links, audits, command]
    }
}

/// An audit report as info rows; nothing yet reads as pending, never as safe.
@MainActor
enum SkillAuditRows {
    static func rows(_ report: SkillAuditReport?, isLoading: Bool, note: String? = nil) -> [SkillsInfoRow] {
        guard let report, !report.audits.isEmpty else {
            let state: String
            if let report {
                state = report.couldNotVerify ? String(localized: "Unable to verify") : String(localized: "Pending")
            } else {
                state = isLoading ? String(localized: "Loading…") : String(localized: "Pending")
            }
            return [SkillsInfoRow(label: String(localized: "Security Audits"), value: state)]
        }
        var rows = note.map { [SkillsInfoRow(label: String(localized: "Audit Scope"), value: $0)] } ?? []
        rows += report.audits.map { audit in
            SkillsInfoRow(
                label: String(localized: "\(audit.displayName) Audit"), value: audit.status.title, url: audit.url,
                tone: audit.status == .fail ? Theme.Colors.destructive : nil)
        }
        return rows
    }
}
