import SwiftUI

/// Open Ports: every listening TCP port, lowest first, the selected one's process beside the list.
struct OpenPortsScreen: PaletteScreen {
    let coordinator: PortCoordinator
    let settings: AppSettings
    let vm: PaletteState
    let metrics: InterfaceMetrics
    let openActions: () -> Void

    var rows: [OpenPort] { coordinator.index.matching(vm.query) }

    var primaryActionTitle: String { settings.portPrimaryAction.title }

    private func port(at selection: Int) -> OpenPort? {
        let rows = rows
        return rows.indices.contains(selection) ? rows[selection] : nil
    }

    func activate(at selection: Int) {
        guard let port = port(at: selection) else { return }
        coordinator.perform(settings.portPrimaryAction, on: port)
    }

    /// ⌘↵ opens the port in the browser, or kills it when opening is already ↵.
    func secondary(at selection: Int) -> Bool {
        guard let port = port(at: selection) else { return false }
        coordinator.perform(secondaryAction, on: port)
        return true
    }

    private var secondaryAction: PortPrimaryAction {
        settings.portPrimaryAction == .openInBrowser ? .kill : .openInBrowser
    }

    func perform(_ shortcut: PaletteShortcut, at selection: Int) -> Bool {
        if shortcut == .restart {
            coordinator.refresh()
            return true
        }
        guard let port = port(at: selection) else { return false }
        switch shortcut {
        // Under Ask Each Time the ⌘K row this chord labels is Terminate, so the chord is too.
        case .quit: coordinator.kill(port, signal: settings.portKillSignal == .ask ? SIGTERM : nil)
        case .forceQuit: coordinator.kill(port, signal: SIGKILL)
        case .copyPath: coordinator.perform(.copyURL, on: port)
        case .copyName: coordinator.perform(.copyPort, on: port)
        case .showInFinder: return coordinator.showInFinder(port.process.path)
        case .edit: coordinator.name(port)
        default: return false
        }
        return true
    }

    func actions(at selection: Int) -> PopoverMenuContent? {
        guard let port = port(at: selection) else { return nil }
        return OpenPortActionsMenu.content(
            port: port, primary: settings.portPrimaryAction, secondary: secondaryAction,
            asksForSignal: settings.portKillSignal == .ask, coordinator: coordinator)
    }

    func body(selection: Int, scroll: ScrollIntent) -> AnyView {
        AnyView(content(selection: selection, scroll: scroll))
    }

    @ViewBuilder
    private func content(selection: Int, scroll: ScrollIntent) -> some View {
        let rows = rows
        if rows.isEmpty {
            EmptyResults(text: emptyText)
        } else {
            let selected = rows.indices.contains(selection) ? rows[selection] : nil
            HStack(spacing: 0) {
                OpenPortsList(
                    ports: rows, selectedID: selected?.id, scroll: scroll,
                    onSelect: { port in
                        if let index = rows.firstIndex(of: port) { vm.selection = index }
                    },
                    onActivate: { activate(at: vm.selection) },
                    onActions: { port in
                        if let index = rows.firstIndex(of: port) { vm.selection = index }
                        openActions()
                    }
                )
                .frame(width: metrics.size.clipboardListWidth)
                Rectangle().fill(Theme.Colors.separator).frame(width: Theme.Size.hairline)
                OpenPortDetail(port: selected)
            }
        }
    }

    private var emptyText: String {
        guard coordinator.hasScanned else { return String(localized: "Scanning ports…") }
        return vm.query.trimmingCharacters(in: .whitespaces).isEmpty
            ? String(localized: "No process is listening on a TCP port")
            : String(localized: "No matching ports")
    }
}

@MainActor
enum OpenPortActionsMenu {
    static func content(
        port: OpenPort, primary: PortPrimaryAction, secondary: PortPrimaryAction,
        asksForSignal: Bool, coordinator: PortCoordinator
    ) -> PopoverMenuContent {
        let leading = [primary, secondary]
        var items = [
            item(primary, port: port, shortcut: "↵", coordinator: coordinator),
            item(secondary, port: port, shortcut: "⌘↵", coordinator: coordinator)
        ]
        items += killItems(
            port: port, leading: leading, asksForSignal: asksForSignal, coordinator: coordinator)
        items += copyItems(port: port, leading: leading, coordinator: coordinator)
        if !leading.contains(.showInFinder), port.process.path != nil {
            items.append(
                item(
                    .showInFinder, port: port, shortcut: "⌘F", coordinator: coordinator,
                    startsSection: true))
        }
        if let parentPath = port.process.parent?.path {
            items.append(
                PopoverMenuItem(
                    title: String(localized: "Show Parent in Finder"), systemImage: "folder",
                    startsSection: leading.contains(.showInFinder) || port.process.path == nil
                ) {
                    _ = coordinator.showInFinder(parentPath)
                })
        }
        items.append(
            PopoverMenuItem(
                title: port.name == nil
                    ? String(localized: "Name Port…") : String(localized: "Rename Port…"),
                systemImage: "tag", startsSection: true, shortcut: "⌘E"
            ) {
                coordinator.name(port)
            })
        items.append(
            PopoverMenuItem(
                title: String(localized: "Reload"), systemImage: "arrow.clockwise", shortcut: "⌘R"
            ) {
                coordinator.refresh()
            })
        return PopoverMenuContent(header: port.label, items: items)
    }

    /// With Ask Each Time the menu itself is the question: one row per signal, no dialog after.
    private static func killItems(
        port: OpenPort, leading: [PortPrimaryAction], asksForSignal: Bool,
        coordinator: PortCoordinator
    ) -> [PopoverMenuItem] {
        var items: [PopoverMenuItem] = []
        if asksForSignal {
            items.append(
                PopoverMenuItem(
                    title: PortKillSignal.terminate.title, systemImage: "xmark.circle",
                    startsSection: true, shortcut: "⌃⇧Q", isDestructive: true
                ) {
                    coordinator.kill(port, signal: SIGTERM)
                })
        } else if !leading.contains(.kill) {
            items.append(
                item(
                    .kill, port: port, shortcut: "⌃⇧Q", coordinator: coordinator,
                    startsSection: true))
        }
        items.append(
            PopoverMenuItem(
                title: PortKillSignal.kill.title, systemImage: "xmark.octagon",
                startsSection: items.isEmpty, shortcut: "⌃⌥⇧Q", isDestructive: true
            ) {
                coordinator.kill(port, signal: SIGKILL)
            })
        if let parent = port.process.parent, parent.isKillable {
            let name = parent.name ?? String(parent.pid)
            items.append(
                PopoverMenuItem(
                    title: String(localized: "Kill Parent “\(name)”…"),
                    systemImage: "arrow.up.square",
                    isDestructive: true
                ) {
                    coordinator.killParent(of: port)
                })
        }
        return items
    }

    private static func copyItems(
        port: OpenPort, leading: [PortPrimaryAction], coordinator: PortCoordinator
    ) -> [PopoverMenuItem] {
        var items: [PopoverMenuItem] = []
        let chords: [(PortPrimaryAction, String)] = [(.copyURL, "⌃⌘C"), (.copyPort, "⌥⌘C")]
        for (action, chord) in chords where !leading.contains(action) {
            items.append(
                item(
                    action, port: port, shortcut: chord, coordinator: coordinator,
                    startsSection: items.isEmpty))
        }
        items.append(
            PopoverMenuItem(
                title: String(localized: "Copy PID"), systemImage: "number",
                startsSection: items.isEmpty
            ) {
                coordinator.copy(
                    String(port.process.pid), confirmation: String(localized: "PID copied"))
            })
        if let commandLine = port.process.commandLine {
            items.append(
                PopoverMenuItem(
                    title: String(localized: "Copy Command Line"), systemImage: "terminal"
                ) {
                    coordinator.copy(
                        commandLine, confirmation: String(localized: "Command line copied"))
                })
        }
        return items
    }

    private static func item(
        _ action: PortPrimaryAction, port: OpenPort, shortcut: String?,
        coordinator: PortCoordinator, startsSection: Bool = false
    ) -> PopoverMenuItem {
        PopoverMenuItem(
            title: action.title, systemImage: action.systemImage, startsSection: startsSection,
            shortcut: shortcut, isDestructive: action == .kill
        ) {
            coordinator.perform(action, on: port)
        }
    }
}

extension PortPrimaryAction {
    var systemImage: String {
        switch self {
        case .kill: "xmark.octagon"
        case .openInBrowser: "safari"
        case .copyURL: "link"
        case .copyPort: "doc.on.doc"
        case .showInFinder: "folder"
        }
    }
}

extension PortExposure {
    /// Green stays on this Mac, blue reaches one network, orange is open to every network.
    var color: Color {
        switch self {
        case .loopback: Theme.Colors.success
        case .specificInterface: Theme.Colors.primaryAction
        case .allInterfaces: Theme.Colors.warning
        }
    }
}
