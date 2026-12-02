import Foundation

/// Skills' action surface: its four commands, and every install, removal, copy and open.
@MainActor
final class SkillsCoordinator {
    let search = SkillSearchSession()
    let library = SkillLibrary()
    let detail = SkillDetailSession()
    let plugins = AgentPluginsSession()
    let package = AgentPackageSession()
    let install = SkillInstallSession()

    private unowned let core: AppCore
    /// One CLI run at a time: concurrent npx runs race in its shared cache.
    private var isRunningCommand = false

    static let modes: Set<PaletteMode> = [
        .skillSearch, .skillDetail, .skillInstall, .installedSkills, .agentPlugins, .agentPackage
    ]

    init(core: AppCore) {
        self.core = core
    }

    // MARK: - Commands

    func showSearch(query: String? = nil) {
        show(.skillSearch, seeding: query)
    }

    func showInstalledSkills() {
        show(.installedSkills, seeding: nil)
    }

    func showPlugins() {
        show(.agentPlugins, seeding: nil)
    }

    func showPackageInspector(path: String? = nil) {
        show(.agentPackage, seeding: path)
    }

    private func show(_ mode: PaletteMode, seeding query: String?) {
        core.paletteCoordinator.togglePalette(mode: mode, seeding: query)
        guard core.paletteCoordinator.isShowing(mode) else { return }
        modeChanged(to: mode, query: core.palette.query)
    }

    // MARK: - Palette hooks

    /// The screen for one of `modes`; the palette resolves it once per render.
    func screen(
        for mode: PaletteMode, vm: PaletteState, metrics: InterfaceMetrics, openActions: @escaping () -> Void
    ) -> any PaletteScreen {
        switch mode {
        case .skillDetail: SkillDetailScreen(coordinator: self)
        case .skillInstall: SkillInstallScreen(coordinator: self, vm: vm, openActions: openActions)
        case .installedSkills:
            InstalledSkillsScreen(coordinator: self, vm: vm, metrics: metrics, openActions: openActions)
        case .agentPlugins: AgentPluginsScreen(coordinator: self, vm: vm, metrics: metrics, openActions: openActions)
        case .agentPackage: AgentPackageScreen(coordinator: self, vm: vm)
        default: SkillSearchScreen(coordinator: self, vm: vm, openActions: openActions)
        }
    }

    /// Loads what a screen shows as it opens, and lets go of everything once none is open.
    func modeChanged(to mode: PaletteMode, query: String) {
        switch mode {
        case .skillSearch:
            library.refreshIfNeeded()
            search.search(query)
        case .installedSkills:
            if !library.isScanning { library.refresh(checkingUpdates: true) }
        case .agentPlugins:
            if !plugins.isScanning { plugins.refresh() }
        case .agentPackage:
            package.pathChanged(query, immediately: true)
        default:
            guard !Self.modes.contains(mode) else { return }
            release()
        }
    }

    func queryChanged(_ query: String, in mode: PaletteMode) {
        switch mode {
        case .skillSearch: search.search(query)
        case .agentPackage: package.pathChanged(query)
        default: break
        }
    }

    private func release() {
        search.reset()
        detail.release()
        plugins.release()
        package.release()
        install.release()
        library.releaseDetails()
    }

    /// The folder picker is a modal window, so the palette steps aside and comes back with it.
    func choosePackageFolder() {
        core.paletteCoordinator.hidePalette(restoreFocus: false)
        guard
            let folder = FolderPicker.choose(
                message: String(localized: "Choose a skill or plugin folder to inspect."),
                startingAt: URL(fileURLWithPath: NSHomeDirectory()))
        else { return }
        showPackageInspector(path: folder.path)
    }

    // MARK: - Registry skills

    func match(for skill: RegistrySkill) -> InstalledSkillMatch {
        InstalledSkillMatch.match(skill, installedByName: library.installedIndex)
    }

    func openDetail(_ skill: RegistrySkill) {
        detail.open(skill)
        library.loadAudits(for: skill)
        core.paletteCoordinator.navigate(to: .skillDetail)
    }

    func copyContents(of skill: RegistrySkill) {
        Task {
            core.showProgress(String(localized: "Fetching skill contents…"))
            let text = await detail.content(for: skill)
            core.hideProgress()
            guard let text, !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
                core.showMessage(String(localized: "No skill contents found"), tone: .danger)
                return
            }
            copy(text, confirmation: String(localized: "Copied skill contents"))
        }
    }

    func copy(_ text: String, confirmation: String) {
        core.paletteCoordinator.hidePalette(restoreFocus: false)
        Paster.copyPlainText(text)
        core.showMessage(confirmation)
    }

    func open(_ url: URL?) {
        guard let url else { return }
        core.paletteCoordinator.hidePalette(restoreFocus: false)
        AppLauncher.open(url)
    }

    // MARK: - Install

    /// Detected agents first, then every other agent the CLI supports.
    var installableAgents: (detected: [String], other: [String]) {
        let detected = library.detectedAgents.map(\.displayName)
        let other = library.agents.map(\.displayName).filter { !detected.contains($0) && $0 != "Universal" }
        return (detected, other)
    }

    func beginInstall(_ skill: RegistrySkill) {
        let agents = installableAgents
        install.begin(
            skill, match: match(for: skill), defaults: core.settings.skillsDefaultAgents,
            available: agents.detected + agents.other)
        library.loadAudits(for: skill)
        core.paletteCoordinator.navigate(to: .skillInstall)
    }

    /// Audits first, then a confirmation that says how risky it is, then the CLI.
    func confirmInstall() async {
        guard let skill = install.skill else { return }
        let agents = install.chosenAgents
        guard !agents.isEmpty else {
            core.showMessage(String(localized: "Select at least one agent"), tone: .danger)
            return
        }
        let report: SkillAuditReport
        if let cached = library.audits[skill.id] {
            report = cached
        } else {
            core.showProgress(String(localized: "Checking security audits…"))
            report = await SkillsRegistryClient.audits(for: skill)
            core.hideProgress()
        }
        let risk = SkillInstallRisk(report)
        let replacing = install.isReplacing
        let confirmTitle =
            switch (risk.isRisky, replacing) {
            case (true, true): String(localized: "Replace Anyway")
            case (true, false): String(localized: "Install Anyway")
            case (false, true): String(localized: "Replace")
            case (false, false): String(localized: "Install")
            }
        let confirmed = await core.confirm(
            title: risk.title(skillName: skill.name, replacing: replacing),
            message: risk.message(
                agents: agents, replacingAgents: replacing ? install.match.agents : [], source: skill.source),
            symbol: risk.isRisky ? "exclamationmark.shield.fill" : "arrow.down.circle.fill",
            confirmTitle: confirmTitle, tone: risk.isRisky ? .danger : .neutral,
            confirmRole: risk.isRisky || replacing ? .destructive : .standard)
        guard confirmed else { return }
        let agentIDs = agents.map { SkillAgentCatalog.cliID(for: $0, in: library.agents) }
        let arguments = SkillsCommandLine.installArguments(
            source: skill.source, skillID: skill.skillId, agentIDs: agentIDs)
        guard
            await runSkillsCLI(
                arguments, progress: String(localized: "Installing \(skill.name)…"),
                failureTitle: String(localized: "Couldn’t install “\(skill.name)”"))
        else { return }
        core.showMessage(String(localized: "\(skill.name) is now available"))
        library.refresh(checkingUpdates: false)
        if core.palette.mode == .skillInstall { _ = core.palette.pop(preservingSelection: true) }
    }

    // MARK: - Installed skills

    func copyContents(of skill: InstalledSkill) {
        Task {
            let path = skill.skillFile
            let text = await Self.read(path)
            guard let text, !text.isEmpty else {
                core.showMessage(String(localized: "No SKILL.md found"), tone: .danger)
                return
            }
            copy(text, confirmation: String(localized: "Copied skill contents"))
        }
    }

    @concurrent
    private static func read(_ path: String) async -> String? {
        try? String(contentsOfFile: path, encoding: .utf8)
    }

    func showInFinder(_ path: String) {
        core.paletteCoordinator.hidePalette(restoreFocus: false)
        AppLauncher.showInFinder(URL(fileURLWithPath: path))
    }

    /// SKILL.md in whatever app opens Markdown on this Mac.
    func openInEditor(_ skill: InstalledSkill) {
        core.paletteCoordinator.hidePalette(restoreFocus: false)
        AppLauncher.open(URL(fileURLWithPath: skill.skillFile))
    }

    /// The CLI removes what it verifiably installed; anything else goes to the Trash.
    func remove(_ skill: InstalledSkill) async {
        if skill.managedBySkillsCLI {
            guard !skill.removableAgents.isEmpty else { return }
            await removeThroughCLI(skill)
        } else {
            await moveToTrash(skill)
        }
    }

    private func removeThroughCLI(_ skill: InstalledSkill) async {
        var chosen = skill.removableAgents
        if chosen.count == 1 {
            let agent = chosen[0]
            guard
                await core.confirm(
                    title: String(localized: "Remove “\(skill.name)” from \(agent)?"),
                    message: String(localized: "This removes the verified \(agent) installation."),
                    symbol: "trash.fill", confirmTitle: String(localized: "Remove"))
            else { return }
        } else {
            let options =
                [DialogAction(title: String(localized: "Remove from All"), role: .destructive)]
                + chosen.map { DialogAction(title: String(localized: "Only \($0)"), role: .destructive) }
                + [DialogAction(title: String(localized: "Cancel"), role: .cancel)]
            let picked = await core.choose(
                title: String(localized: "Remove “\(skill.name)”?"),
                message: String(localized: "Choose which verified installations to remove."),
                symbol: "trash.fill", options: options, defaultIndex: options.count - 1, tone: .danger)
            guard picked < options.count - 1 else { return }
            if picked > 0 { chosen = [chosen[picked - 1]] }
        }
        guard await isStillRemovable(skill.name, agents: chosen) else {
            await core.showNotice(
                title: String(localized: "“\(skill.name)” changed"),
                message: String(localized: "It is no longer a verified Skills CLI installation. Refresh the list."),
                symbol: "exclamationmark.triangle.fill", tone: .danger)
            library.refresh(checkingUpdates: false)
            return
        }
        let agentIDs = chosen.map { SkillAgentCatalog.cliID(for: $0, in: library.agents) }
        guard
            await runSkillsCLI(
                SkillsCommandLine.removeArguments(name: skill.name, agentIDs: agentIDs),
                progress: String(localized: "Removing \(skill.name)…"),
                failureTitle: String(localized: "Couldn’t remove “\(skill.name)”"))
        else { return }
        core.showMessage(String(localized: "Removed \(skill.name)"))
        library.refresh(checkingUpdates: false)
    }

    /// Checked again right before the CLI runs, since the folder may have changed since listing.
    private func isStillRemovable(_ name: String, agents: [String]) async -> Bool {
        let fresh = await Self.scanInstalled()
        guard let current = fresh.first(where: { $0.name == name }), current.managedBySkillsCLI else {
            return false
        }
        return agents.allSatisfy(current.removableAgents.contains)
    }

    @concurrent
    private static func scanInstalled() async -> [InstalledSkill] {
        InstalledSkillScanner().scan()
    }

    private func moveToTrash(_ skill: InstalledSkill) async {
        let locations = skill.locations.filter(InstalledSkillScanner.lexists)
        guard !locations.isEmpty else { return }
        let home = NSHomeDirectory()
        let listed = locations.map { $0.hasPrefix(home) ? "~" + $0.dropFirst(home.count) : $0 }
            .joined(separator: "\n")
        guard
            await core.confirm(
                title: String(localized: "Move “\(skill.name)” to the Trash?"),
                message: String(localized: "The Skills CLI didn’t install this skill, so its folders go to the Trash:")
                    + "\n" + listed,
                symbol: "trash.fill", confirmTitle: String(localized: "Move to Trash"))
        else { return }
        var failure: String?
        for location in locations {
            do {
                try FileManager.default.trashItem(at: URL(fileURLWithPath: location), resultingItemURL: nil)
            } catch {
                failure = error.localizedDescription
            }
        }
        library.refresh(checkingUpdates: false)
        if let failure {
            _ = await core.reportFailure(
                title: String(localized: "Couldn’t move “\(skill.name)” to the Trash"), message: failure,
                symbol: "trash.fill", recovery: nil)
        } else {
            core.showMessage(String(localized: "Moved \(skill.name) to the Trash"))
        }
    }

    // MARK: - Plugins

    func setEnabled(_ plugin: AgentPlugin, _ enabled: Bool) async {
        guard let arguments = plugin.command(enabled ? .enable : .disable) else { return }
        let succeeded = await runHostCLI(
            plugin.host, arguments,
            progress: enabled
                ? String(localized: "Enabling \(plugin.name)…") : String(localized: "Disabling \(plugin.name)…"),
            failureTitle: enabled
                ? String(localized: "Couldn’t enable “\(plugin.name)”")
                : String(localized: "Couldn’t disable “\(plugin.name)”"))
        guard succeeded else { return }
        core.showMessage(
            enabled ? String(localized: "Enabled \(plugin.name)") : String(localized: "Disabled \(plugin.name)"))
        plugins.refresh()
    }

    func removePlugin(_ plugin: AgentPlugin) async {
        guard let arguments = plugin.command(.remove) else { return }
        let message =
            plugin.host == .claudeCode
            ? String(localized: "The plugin is uninstalled from user scope. Its persistent data is kept.")
            : String(localized: "The plugin and its local Codex cache are removed.")
        guard
            await core.confirm(
                title: String(localized: "Remove \(plugin.name) from \(plugin.host.title)?"), message: message,
                symbol: "trash.fill", confirmTitle: String(localized: "Remove Plugin"))
        else { return }
        guard
            await runHostCLI(
                plugin.host, arguments, progress: String(localized: "Removing \(plugin.name)…"),
                failureTitle: String(localized: "Couldn’t remove “\(plugin.name)”"))
        else { return }
        core.showMessage(String(localized: "Removed \(plugin.name)"))
        plugins.refresh()
    }

    // MARK: - Running CLIs

    private struct Toolchain: Sendable {
        let executable: String?
        let environment: [String: String]
        let invalidCustomPath: Bool
    }

    /// Resolved per run, off the main actor: a toolchain installed since last time just works.
    @concurrent
    private static func toolchain(
        executable name: String, customNpx: String?, disablesTelemetry: Bool
    ) async -> Toolchain {
        let home = NSHomeDirectory()
        let environment = ProcessInfo.processInfo.environment
        let fileManager = FileManager.default
        let listDirectory = { (path: String) in (try? fileManager.contentsOfDirectory(atPath: path)) ?? [] }
        var searchPath = SkillsCommandLine.searchPath(
            home: home, environment: environment, customNpx: customNpx, listDirectory: listDirectory,
            exists: fileManager.fileExists(atPath:))
        searchPath.insert((home as NSString).appendingPathComponent(".local/bin"), at: customNpx == nil ? 0 : 1)
        let isExecutable = fileManager.isExecutableFile(atPath:)
        let executable =
            name == "npx"
            ? SkillsCommandLine.resolveNpx(customNpx: customNpx, searchPath: searchPath, isExecutableFile: isExecutable)
            : searchPath.lazy.map { ($0 as NSString).appendingPathComponent(name) }.first(where: isExecutable)
        let invalid = name == "npx" && customNpx != nil && executable == nil
        return Toolchain(
            executable: executable,
            environment: SkillsCommandLine.environment(
                base: environment, path: searchPath.joined(separator: ":"), disablesTelemetry: disablesTelemetry),
            invalidCustomPath: invalid)
    }

    private func runSkillsCLI(_ arguments: [String], progress: String, failureTitle: String) async -> Bool {
        let settings = core.settings
        let customNpx = SkillsCommandLine.expandedCustomPath(settings.skillsNpxPath, home: NSHomeDirectory())
        let toolchain = await Self.toolchain(
            executable: "npx", customNpx: customNpx, disablesTelemetry: settings.skillsDisablesTelemetry)
        guard let npx = toolchain.executable else {
            let message =
                toolchain.invalidCustomPath
                ? String(localized: "The custom npx path in Settings doesn’t point to an executable named npx.")
                : String(localized: "Notchcast couldn’t find npx. Install Node.js, or set a custom npx path in Settings.")
            if await core.reportFailure(
                title: failureTitle, message: message, symbol: "terminal.fill",
                recovery: String(localized: "Open Settings"))
            {
                core.settingsCoordinator.showSettings(tab: .skills)
            }
            return false
        }
        return await run(
            npx, SkillsCommandLine.npxArguments(arguments), environment: toolchain.environment,
            progress: progress, failureTitle: failureTitle)
    }

    private func runHostCLI(
        _ host: AgentPlugin.Host, _ arguments: [String], progress: String, failureTitle: String
    ) async -> Bool {
        let toolchain = await Self.toolchain(executable: host.executable, customNpx: nil, disablesTelemetry: false)
        guard let executable = toolchain.executable else {
            _ = await core.reportFailure(
                title: failureTitle,
                message: String(localized: "The \(host.title) command-line tool wasn’t found on this Mac."),
                symbol: "terminal.fill", recovery: nil)
            return false
        }
        return await run(
            executable, arguments, environment: toolchain.environment, progress: progress,
            failureTitle: failureTitle)
    }

    private func run(
        _ executable: String, _ arguments: [String], environment: [String: String], progress: String,
        failureTitle: String
    ) async -> Bool {
        guard !isRunningCommand else {
            core.showMessage(String(localized: "Another skills command is still running"), tone: .danger)
            return false
        }
        isRunningCommand = true
        defer { isRunningCommand = false }
        core.showProgress(progress)
        let result = await SkillsCommandRunner.run(
            executable: executable, arguments: arguments, environment: environment,
            workingDirectory: NSHomeDirectory(), timeout: SkillsCommandLine.mutatingTimeout)
        core.hideProgress()
        guard !result.succeeded else { return true }
        let reason: String =
            switch result.termination {
            case .timedOut:
                String(localized: "The command didn’t finish within 5 minutes. Check your network connection.")
            case .launchFailed(let detail): detail
            case .exited(let status): String(localized: "The command exited with status \(status).")
            }
        let excerpt = result.excerpt
        _ = await core.reportFailure(
            title: failureTitle, message: excerpt.isEmpty ? reason : reason + "\n\n" + excerpt,
            symbol: "exclamationmark.triangle.fill", recovery: nil)
        return false
    }
}
