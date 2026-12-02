import AppKit

/// Port Manager's action surface: the two screens, killing, copying, naming and the menu bar item.
@MainActor
final class PortCoordinator {
    private let session: PortSession
    private let settings: AppSettings
    private let palette: PaletteState
    private let paletteCoordinator: PaletteCoordinator
    private unowned let core: AppCore
    private var menuBarController: PortMenuBarController?

    init(
        session: PortSession, settings: AppSettings, palette: PaletteState,
        paletteCoordinator: PaletteCoordinator, core: AppCore
    ) {
        self.session = session
        self.settings = settings
        self.palette = palette
        self.paletteCoordinator = paletteCoordinator
        self.core = core
        session.onScan = { [weak self] in self?.menuBarController?.reload() }
    }

    var index: OpenPortIndex {
        OpenPortIndex(processes: session.processes, names: settings.portNames)
    }

    var hasScanned: Bool { session.hasScanned }

    var asksForSignal: Bool { settings.portKillSignal == .ask }

    // MARK: - Screens

    func showOpenPorts() {
        paletteCoordinator.togglePalette(mode: .openPorts)
    }

    func showNamedPorts() {
        paletteCoordinator.togglePalette(mode: .namedPorts)
    }

    /// One scan per open, refresh or kill; nothing scans while no screen or menu asks.
    func refresh() {
        session.refresh()
    }

    // MARK: - Open port actions

    func perform(_ action: PortPrimaryAction, on port: OpenPort) {
        switch action {
        case .kill: kill(port)
        case .openInBrowser: openInBrowser(port)
        case .copyURL: copy(port.url.absoluteString, confirmation: String(localized: "URL copied"))
        case .copyPort: copy(String(port.port), confirmation: String(localized: "Port copied"))
        case .showInFinder: _ = showInFinder(port.process.path)
        }
    }

    /// `signal` nil follows the Kill Signal setting, asking first when it says to.
    func kill(_ port: OpenPort, signal: Int32? = nil) {
        Task { await kill([port.process], label: port.label, signal: signal) }
    }

    func killParent(of port: OpenPort, signal: Int32? = nil) {
        guard let parent = port.process.parent, parent.isKillable, let identity = parent.identity
        else { return }
        let name = parent.name ?? String(parent.pid)
        Task {
            let warning = String(
                localized: "Killing a parent process can crash apps, or even macOS.")
            if signal == nil, settings.portKillSignal == .ask {
                guard let chosen = await askSignal(for: name, message: warning) else { return }
                await send(chosen, to: [(identity, name)], label: name)
                return
            }
            let confirmed = await core.confirm(
                title: String(localized: "Kill Parent Process “\(name)”?"), message: warning,
                symbol: "exclamationmark.triangle", confirmTitle: String(localized: "Kill"))
            guard confirmed else { return }
            let chosen = signal ?? settings.portKillSignal.signal ?? SIGTERM
            await send(chosen, to: [(identity, name)], label: name)
        }
    }

    func openInBrowser(_ port: OpenPort) {
        paletteCoordinator.hidePalette(restoreFocus: false)
        AppLauncher.open(port.url)
    }

    func copy(_ text: String, confirmation: String) {
        paletteCoordinator.hidePalette(restoreFocus: false)
        guard Paster.copyPlainText(text) else {
            core.showMessage(String(localized: "Couldn’t copy"), tone: .danger)
            return
        }
        core.showMessage(confirmation)
    }

    func showInFinder(_ path: String?) -> Bool {
        guard let path else { return false }
        paletteCoordinator.hidePalette(restoreFocus: false)
        AppLauncher.showInFinder(URL(fileURLWithPath: path))
        return true
    }

    /// Named Ports over Open Ports, the port already typed, so ⎋ comes back to the list.
    func name(_ port: OpenPort) {
        paletteCoordinator.navigate(to: .namedPorts)
        let named = port.name.map { NamedPort(port: port.port, name: $0) }
        palette.rewriteQuery(named.map(NamedPortDraft.query(for:)) ?? "\(port.port) ")
    }

    // MARK: - Kill Process Listening on Port

    /// From root search with the port typed, or a shortcut, which asks for the port first.
    func killListeningProcess(port text: String?) {
        guard let text, !text.isEmpty else {
            let entry = CommandCatalog.makeEntry(.killListeningProcess)
            paletteCoordinator.showArguments(of: entry, values: [:])
            return
        }
        paletteCoordinator.hidePalette(restoreFocus: false)
        guard let port = PortNumber.parse(text) else {
            core.showMessage(String(localized: "A port is a number from 1 to 65535"), tone: .danger)
            return
        }
        Task {
            let processes = await Self.listeners(on: port)
            guard !processes.isEmpty else {
                let message = String(localized: "No process is listening on port \(String(port))")
                core.showMessage(message, tone: .danger)
                return
            }
            let names = processes.map(\.name).uniqued().joined(separator: ", ")
            await kill(processes, label: "\(names) (\(port))", signal: nil)
        }
    }

    @concurrent
    private static func listeners(on port: Int) async -> [ListeningProcess] {
        OpenPortIndex(processes: PortScanner.scan(), names: PortNames())
            .processes(listeningOn: port)
    }

    // MARK: - Killing

    private func kill(_ processes: [ListeningProcess], label: String, signal: Int32?) async {
        var chosen = signal ?? settings.portKillSignal.signal
        if chosen == nil {
            let pids = processes.map { String($0.pid) }.joined(separator: ", ")
            chosen = await askSignal(for: label, message: String(localized: "PID \(pids)"))
        }
        guard let chosen else { return }
        await send(chosen, to: processes.map { ($0.identity, $0.name) }, label: label)
    }

    private func askSignal(for subject: String, message: String) async -> Int32? {
        let choice = await core.choose(
            title: String(localized: "Kill “\(subject)”?"), message: message,
            symbol: "xmark.octagon",
            options: [
                DialogAction(title: PortKillSignal.terminate.title),
                DialogAction(title: PortKillSignal.kill.title, role: .destructive),
                DialogAction(title: String(localized: "Cancel"), role: .cancel)
            ],
            defaultIndex: 0, tone: .danger)
        switch choice {
        case 0: return SIGTERM
        case 1: return SIGKILL
        default: return nil
        }
    }

    /// Signals every target, refreshes once, then reports; a SIGTERM survivor is offered SIGKILL.
    private func send(
        _ signal: Int32, to targets: [(identity: ProcessIdentity, name: String)], label: String
    ) async {
        var survivors: [(identity: ProcessIdentity, name: String)] = []
        var failures: [String] = []
        for target in targets {
            let outcome = await ProcessSignalRunner.send(signal, to: target.identity)
            switch outcome {
            case .exited, .alreadyGone: break
            case .survived: survivors.append(target)
            case .replaced, .notPermitted, .failed:
                failures.append(Self.failure(outcome, name: target.name, pid: target.identity.pid))
            }
        }
        refresh()
        if !failures.isEmpty {
            _ = await core.reportFailure(
                title: String(localized: "Couldn’t Kill “\(label)”"),
                message: failures.joined(separator: "\n"), symbol: "exclamationmark.triangle",
                recovery: nil)
        } else if !survivors.isEmpty {
            let canForce = signal != SIGKILL
            let forced = await core.reportFailure(
                title: String(localized: "“\(label)” Is Still Running"),
                message: canForce
                    ? String(localized: "It didn’t exit after SIGTERM.")
                    : String(localized: "It didn’t exit after SIGKILL."),
                symbol: "exclamationmark.triangle",
                recovery: canForce ? PortKillSignal.kill.title : nil)
            if forced { await send(SIGKILL, to: survivors, label: label) }
        } else {
            core.showMessage(String(localized: "Killed \(label)"))
        }
    }

    private static func failure(_ outcome: SignalOutcome, name: String, pid: Int32) -> String {
        switch outcome {
        case .replaced:
            String(
                localized: """
                    PID \(String(pid)) now belongs to another process, so nothing was killed.
                    """)
        case .notPermitted:
            String(localized: "\(name) (PID \(String(pid))) belongs to another user.")
        case .failed(let code):
            "\(name) (PID \(pid)): \(String(cString: strerror(code)))"
        case .exited, .survived, .alreadyGone:
            ""
        }
    }

    // MARK: - Named ports

    func saveName(_ draft: NamedPortDraft) {
        settings.portNames = settings.portNames.setting(draft.name, for: draft.port)
        // Named from Open Ports' Name Port, so the list it came from is where it goes back to.
        if !palette.pop() { palette.rewriteQuery("") }
        core.showMessage(String(localized: "Named port \(String(draft.port)) “\(draft.name)”"))
    }

    func editName(_ entry: NamedPort) {
        palette.rewriteQuery(NamedPortDraft.query(for: entry))
    }

    func deleteName(_ entry: NamedPort) async {
        let confirmed = await core.confirm(
            title: String(localized: "Delete “\(entry.name)”?"),
            message: String(localized: "Port \(String(entry.port)) loses its name."),
            symbol: "trash",
            confirmTitle: String(localized: "Delete"))
        guard confirmed else { return }
        settings.portNames = settings.portNames.removing(entry.port)
    }

    // MARK: - Menu bar

    /// Created only while the setting is on, and torn down with it.
    func applyMenuBarItem() {
        let shows = settings.portsShowInMenuBar
        guard shows != (menuBarController != nil) else { return }
        menuBarController?.remove()
        menuBarController = shows ? PortMenuBarController(coordinator: self) : nil
    }

    func showSettings() {
        core.settingsCoordinator.showSettings(tab: .ports)
    }
}

private extension Array where Element: Hashable {
    func uniqued() -> [Element] {
        var seen = Set<Element>()
        return filter { seen.insert($0).inserted }
    }
}
