import AppKit

/// The cup in the menu bar: filled while caffeinated, with the quick actions in its menu.
@MainActor
final class KeepAwakeMenuBarController: NSObject, NSMenuDelegate {
    private unowned let coordinator: KeepAwakeCoordinator
    private let status = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
    private let menu = NSMenu()
    private var shown: (icon: KeepAwakeMenuBarIcon, isActive: Bool)?

    init(coordinator: KeepAwakeCoordinator) {
        self.coordinator = coordinator
        super.init()
        status.autosaveName = "KeepAwake"
        menu.delegate = self
        menu.autoenablesItems = false
        status.menu = menu
    }

    func remove() {
        menu.cancelTracking()
        NSStatusBar.system.removeStatusItem(status)
    }

    func update(icon: KeepAwakeMenuBarIcon, isActive: Bool) {
        guard shown?.icon != icon || shown?.isActive != isActive else { return }
        shown = (icon, isActive)
        let description =
            isActive ? String(localized: "Caffeinated") : String(localized: "Not caffeinated")
        status.button?.image = NSImage(
            systemSymbolName: icon.symbol(isActive: isActive), accessibilityDescription: description)
    }

    /// Rebuilt on every open, so the time left is current without a timer running in between.
    func menuNeedsUpdate(_ menu: NSMenu) {
        menu.removeAllItems()
        let active = coordinator.active
        let statusLine = NSMenuItem(
            title: KeepAwakeText.status(of: active, now: Date()), action: nil, keyEquivalent: "")
        statusLine.isEnabled = false
        menu.addItem(statusLine)
        let stop = item(CommandID.decaffeinate.name, action: #selector(decaffeinate))
        stop.isEnabled = active != nil
        menu.addItem(stop)

        menu.addItem(.separator())
        menu.addItem(.sectionHeader(title: String(localized: "Caffeinate")))
        let indefinite = item(String(localized: "Indefinitely"), action: #selector(caffeinateIndefinitely))
        indefinite.state = active?.reason == .indefinite ? .on : .off
        menu.addItem(indefinite)
        for (index, preset) in KeepAwakeDuration.presets.enumerated() {
            let entry = item(KeepAwakeText.duration(preset.seconds), action: #selector(caffeinateForPreset))
            entry.tag = index
            entry.state = active?.reason == .duration(preset) ? .on : .off
            menu.addItem(entry)
        }
        menu.addItem(item(String(localized: "Until…"), action: #selector(caffeinateUntil)))
        menu.addItem(item(String(localized: "While an App Is Running…"), action: #selector(caffeinateWhile)))

        menu.addItem(.separator())
        menu.addItem(item(String(localized: "Schedule Caffeination…"), action: #selector(schedule)))
        menu.addItem(item(String(localized: "Keep Awake Settings…"), action: #selector(openSettings)))
    }

    private func item(_ title: String, action: Selector) -> NSMenuItem {
        let item = NSMenuItem(title: title, action: action, keyEquivalent: "")
        item.target = self
        return item
    }

    @objc private func decaffeinate() {
        coordinator.decaffeinate()
    }

    /// A checked row is the session already running, so choosing it again stops it.
    @objc private func caffeinateIndefinitely(_ sender: NSMenuItem) {
        sender.state == .on ? coordinator.decaffeinate() : coordinator.caffeinate()
    }

    @objc private func caffeinateForPreset(_ sender: NSMenuItem) {
        guard KeepAwakeDuration.presets.indices.contains(sender.tag) else { return }
        sender.state == .on
            ? coordinator.decaffeinate() : coordinator.caffeinate(for: KeepAwakeDuration.presets[sender.tag])
    }

    @objc private func caffeinateUntil() {
        coordinator.run(.caffeinateUntil)
    }

    @objc private func caffeinateWhile() {
        coordinator.run(.caffeinateWhile)
    }

    @objc private func schedule() {
        coordinator.run(.scheduleCaffeination)
    }

    @objc private func openSettings() {
        coordinator.showSettings()
    }
}
