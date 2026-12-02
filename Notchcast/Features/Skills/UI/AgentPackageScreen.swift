import SwiftUI

/// Inspect Agent Package: the search field is a folder path, inspected as typing pauses.
struct AgentPackageScreen: PaletteScreen {
    let coordinator: SkillsCoordinator
    let vm: PaletteState

    private var session: AgentPackageSession { coordinator.package }

    var rows: [AgentPackageInspection] { session.inspection.map { [$0] } ?? [] }

    var actsWithoutRows: Bool { true }

    var primaryActionTitle: String { String(localized: "Inspect Again") }

    func activate(at selection: Int) {
        session.pathChanged(vm.query, immediately: true)
    }

    func secondary(at selection: Int) -> Bool {
        guard let root = session.inspection?.root else { return false }
        coordinator.showInFinder(root)
        return true
    }

    func perform(_ shortcut: PaletteShortcut, at selection: Int) -> Bool {
        switch shortcut {
        case .openInApp:
            coordinator.choosePackageFolder()
        case .copyPath:
            guard let root = session.inspection?.root else { return false }
            coordinator.copy(root, confirmation: String(localized: "Copied package path"))
        case .showInFinder:
            guard let root = session.inspection?.root else { return false }
            coordinator.showInFinder(root)
        default: return false
        }
        return true
    }

    func actions(at selection: Int) -> PopoverMenuContent? {
        var items = [
            PopoverMenuItem(title: String(localized: "Inspect Again"), systemImage: "arrow.clockwise", shortcut: "↵") {
                session.pathChanged(vm.query, immediately: true)
            },
            PopoverMenuItem(
                title: String(localized: "Choose Folder…"), systemImage: "folder.badge.questionmark", shortcut: "⌘O"
            ) { coordinator.choosePackageFolder() }
        ]
        if let root = session.inspection?.root {
            items += [
                PopoverMenuItem(
                    title: String(localized: "Show in Finder"), systemImage: "folder", startsSection: true,
                    shortcut: "⌘↵"
                ) { coordinator.showInFinder(root) },
                PopoverMenuItem(title: String(localized: "Copy Package Path"), systemImage: "doc.on.doc", shortcut: "⌃⌘C") {
                    coordinator.copy(root, confirmation: String(localized: "Copied package path"))
                }
            ]
        }
        return PopoverMenuContent(header: session.inspection?.name, items: items)
    }

    func body(selection: Int, scroll: ScrollIntent) -> AnyView {
        if session.path.isEmpty {
            return AnyView(
                EmptyResults(
                    text: String(localized: "Type the path of a skill or plugin folder"),
                    detail: String(localized: "Inspection reads the package; it never installs it or runs its code."),
                    systemImage: "checkmark.seal"))
        }
        switch session.outcome {
        case .inspected(let inspection)?:
            return AnyView(AgentPackageReport(inspection: inspection))
        case .failed(let message)?:
            return AnyView(
                EmptyResults(
                    text: String(localized: "Unable to inspect this package"), detail: message,
                    systemImage: "exclamationmark.triangle"))
        case nil:
            return AnyView(EmptyResults(text: String(localized: "Inspecting…"), systemImage: "checkmark.seal"))
        }
    }
}

/// The inspection, section by section, in the order a reviewer reads it.
private struct AgentPackageReport: View {
    @Environment(\.metrics) private var metrics
    let inspection: AgentPackageInspection

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: metrics.spacing.xl) {
                header
                if !inspection.issues.isEmpty { issues }
                skills
                if inspection.kind == .agentPlugin { servers }
                if inspection.kind != .skill { entries }
                Text("Inspection only. No package code was run or installed.")
                    .font(.callout)
                    .foregroundStyle(.tertiary)
            }
            .frame(maxWidth: .infinity, alignment: .topLeading)
            .padding(metrics.spacing.xl)
        }
        .thinScrollbar()
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: metrics.spacing.sm) {
            HStack(spacing: metrics.spacing.md) {
                Image(systemName: inspection.valid ? "checkmark.seal.fill" : "exclamationmark.triangle.fill")
                    .foregroundStyle(inspection.valid ? Theme.Colors.success : Theme.Colors.warning)
                Text(verbatim: inspection.name ?? String(localized: "Agent Package"))
                    .font(.title3.weight(.semibold))
            }
            SkillsInfoPanel(groups: [
                [
                    SkillsInfoRow(label: String(localized: "Format"), value: inspection.kind.title),
                    SkillsInfoRow(label: String(localized: "Validation"), value: inspection.validationSummary),
                    SkillsInfoRow(label: String(localized: "Folder"), value: inspection.root)
                ]
                    + (inspection.version.map { [SkillsInfoRow(label: String(localized: "Version"), value: $0)] } ?? [])
                    + (inspection.description.map { [SkillsInfoRow(label: String(localized: "Description"), value: $0)] }
                        ?? [])
            ])
        }
    }

    private var issues: some View {
        ReportSection(title: String(localized: "Validation Issues")) {
            ForEach(inspection.issues) { issue in
                Label {
                    VStack(alignment: .leading, spacing: metrics.spacing.xxs) {
                        Text(verbatim: issue.message)
                        Text(verbatim: issue.path).font(.caption).foregroundStyle(.secondary)
                    }
                } icon: {
                    Image(systemName: issue.level == .error ? "xmark.octagon.fill" : "exclamationmark.triangle.fill")
                        .foregroundStyle(issue.level == .error ? Theme.Colors.destructive : Theme.Colors.warning)
                }
            }
        }
    }

    private var skills: some View {
        ReportSection(title: String(localized: "Skills")) {
            if inspection.skills.isEmpty {
                Text("No skills found.").foregroundStyle(.secondary)
            }
            ForEach(inspection.skills) { skill in
                VStack(alignment: .leading, spacing: metrics.spacing.xs) {
                    HStack(spacing: metrics.spacing.sm) {
                        Image(systemName: skill.valid ? "checkmark.circle.fill" : "exclamationmark.triangle.fill")
                            .foregroundStyle(skill.valid ? Theme.Colors.success : Theme.Colors.warning)
                        Text(verbatim: skill.name).fontWeight(.semibold)
                        Text(verbatim: skill.path).foregroundStyle(.secondary)
                    }
                    if let description = skill.description { Text(verbatim: description) }
                    SkillsInfoPanel(groups: [Self.details(skill)])
                }
            }
        }
    }

    private static func details(_ skill: AgentPackageInspection.Skill) -> [SkillsInfoRow] {
        var rows: [SkillsInfoRow] = []
        if let license = skill.license { rows.append(SkillsInfoRow(label: String(localized: "License"), value: license)) }
        if let compatibility = skill.compatibility {
            rows.append(SkillsInfoRow(label: String(localized: "Compatibility"), value: compatibility))
        }
        if let tools = skill.allowedTools {
            rows.append(SkillsInfoRow(label: String(localized: "Allowed Tools (experimental)"), value: tools))
        }
        for entry in skill.metadata {
            rows.append(SkillsInfoRow(label: entry.key, value: entry.value))
        }
        if !skill.files.isEmpty {
            rows.append(SkillsInfoRow(label: String(localized: "Resources"), value: skill.files.joined(separator: "\n")))
        }
        return rows
    }

    private var servers: some View {
        ReportSection(title: String(localized: "MCP Servers")) {
            if inspection.mcpServers.isEmpty {
                Text("No MCP servers found.").foregroundStyle(.secondary)
            }
            ForEach(inspection.mcpServers) { server in
                Label {
                    Text(verbatim: "\(server.name) (\(server.type))")
                } icon: {
                    Image(systemName: server.valid ? "checkmark.circle.fill" : "xmark.octagon.fill")
                        .foregroundStyle(server.valid ? Theme.Colors.success : Theme.Colors.destructive)
                }
            }
        }
    }

    private var entries: some View {
        ReportSection(title: String(localized: "Package Entries")) {
            Text(verbatim: inspection.entries.joined(separator: "\n"))
                .font(.system(.callout, design: .monospaced))
                .textSelection(.enabled)
        }
    }
}

private struct ReportSection<Content: View>: View {
    @Environment(\.metrics) private var metrics
    let title: String
    @ViewBuilder let content: () -> Content

    var body: some View {
        VStack(alignment: .leading, spacing: metrics.spacing.sm) {
            Text(verbatim: title)
                .font(metrics.typography.sectionHeader)
                .foregroundStyle(.secondary)
            content()
        }
    }
}
