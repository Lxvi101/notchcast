import AppKit

/// Open Ports in the menu bar. The menu is built only as it opens, so at rest it costs nothing.
@MainActor
final class PortMenuBarController: NSObject, NSMenuDelegate {
    private unowned let coordinator: PortCoordinator
    private let status = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
    private let menu = NSMenu()
    private var isOpen = false

    init(coordinator: PortCoordinator) {
        self.coordinator = coordinator
        super.init()
        status.autosaveName = "Open Ports"
        menu.delegate = self
        menu.autoenablesItems = false
        status.menu = menu
        status.button?.image = NSImage(
            systemSymbolName: CommandID.openPorts.sfSymbol,
            accessibilityDescription: CommandID.openPorts.name)
    }

    func remove() {
        menu.cancelTracking()
        NSStatusBar.system.removeStatusItem(status)
    }

    /// A scan landed; only an open menu is rebuilt, a closed one rebuilds as it next opens.
    func reload() {
        guard isOpen else { return }
        rebuild()
    }

    func menuNeedsUpdate(_ menu: NSMenu) {
        rebuild()
        coordinator.refresh()
    }

    func menuWillOpen(_ menu: NSMenu) { isOpen = true }

    func menuDidClose(_ menu: NSMenu) { isOpen = false }

    private func rebuild() {
        menu.removeAllItems()
        menu.addItem(.sectionHeader(title: CommandID.openPorts.name))
        let ports = coordinator.index.ports
        if ports.isEmpty {
            let empty =
                coordinator.hasScanned
                ? String(localized: "No Open Ports") : String(localized: "Scanning…")
            menu.addItem(disabled(empty))
        }
        for port in ports { menu.addItem(item(for: port)) }
        menu.addItem(.separator())
        menu.addItem(
            action(String(localized: "Show Open Ports…")) { [unowned self] in
                coordinator.showOpenPorts()
            })
        menu.addItem(
            action(String(localized: "Port Manager Settings…")) { [unowned self] in
                coordinator.showSettings()
            })
    }

    private func item(for port: OpenPort) -> NSMenuItem {
        let title = port.name.map { "\(port.port)  \($0) · \(port.process.name)" }
            ?? "\(port.port)  \(port.process.name)"
        let item = NSMenuItem(title: title, action: nil, keyEquivalent: "")
        item.image = NSImage(
            systemSymbolName: "circle.fill", accessibilityDescription: port.exposure.title)?
            .withSymbolConfiguration(
                NSImage.SymbolConfiguration(pointSize: 7, weight: .regular)
                    .applying(.init(paletteColors: [Self.color(of: port.exposure)])))
        item.toolTip = port.exposure.title
        let submenu = NSMenu()
        submenu.autoenablesItems = false
        submenu.addItem(.sectionHeader(title: "\(port.process.name) (PID \(port.process.pid))"))
        submenu.addItem(
            action(String(localized: "Open in Browser")) { [unowned self] in
                coordinator.openInBrowser(port)
            })
        submenu.addItem(
            action(String(localized: "Copy URL")) { [unowned self] in
                coordinator.copy(
                    port.url.absoluteString, confirmation: String(localized: "URL copied"))
            })
        submenu.addItem(.separator())
        for kill in killItems(for: port) { submenu.addItem(kill) }
        item.submenu = submenu
        return item
    }

    /// With Ask Each Time, the submenu itself is the question: one row per signal.
    private func killItems(for port: OpenPort) -> [NSMenuItem] {
        guard coordinator.asksForSignal else {
            return [
                action(String(localized: "Kill Process")) { [unowned self] in
                    coordinator.kill(port)
                }
            ]
        }
        return [PortKillSignal.terminate, .kill].map { choice in
            action(choice.title) { [unowned self] in coordinator.kill(port, signal: choice.signal) }
        }
    }

    private static func color(of exposure: PortExposure) -> NSColor {
        NSColor(exposure.color)
    }

    private func disabled(_ title: String) -> NSMenuItem {
        let item = NSMenuItem(title: title, action: nil, keyEquivalent: "")
        item.isEnabled = false
        return item
    }

    private func action(_ title: String, perform: @escaping () -> Void) -> NSMenuItem {
        let item = NSMenuItem(
            title: title, action: #selector(PortMenuAction.run), keyEquivalent: "")
        let target = PortMenuAction(perform)
        item.target = target
        item.representedObject = target
        return item
    }
}

/// An item's target, kept alive by the item's `representedObject` because `target` is weak.
@MainActor
private final class PortMenuAction: NSObject {
    private let perform: () -> Void

    init(_ perform: @escaping () -> Void) {
        self.perform = perform
    }

    @objc func run() { perform() }
}
