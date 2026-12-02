import AppKit

/// The opt-in menu bar item: Pick Color, then favourite and recent colours, rebuilt as it opens.
@MainActor
final class ColorPickerMenuBarController: NSObject, NSMenuDelegate {
    private static let listedColors = 9
    private static let swatchSide: CGFloat = 14

    private unowned let coordinator: ColorPickerCoordinator
    private let status = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
    private let menu = NSMenu()

    init(coordinator: ColorPickerCoordinator) {
        self.coordinator = coordinator
        super.init()
        status.autosaveName = "ColorPicker"
        menu.delegate = self
        menu.autoenablesItems = false
        status.menu = menu
        status.button?.image = NSImage(
            systemSymbolName: CommandID.pickColor.sfSymbol,
            accessibilityDescription: String(localized: "Color Picker"))
    }

    func remove() {
        menu.cancelTracking()
        NSStatusBar.system.removeStatusItem(status)
    }

    func menuNeedsUpdate(_ menu: NSMenu) {
        menu.removeAllItems()
        menu.addItem(item(CommandID.pickColor.name, action: #selector(pickColor)))
        let history = coordinator.store.history
        let favorites = history.favorites.prefix(Self.listedColors)
        if !favorites.isEmpty {
            menu.addItem(.separator())
            menu.addItem(.sectionHeader(title: String(localized: "Favorites")))
            for (index, saved) in favorites.enumerated() {
                menu.addItem(colorItem(saved, shortcut: index + 1))
            }
            menu.addItem(item(CommandID.favoriteColors.name, action: #selector(showFavorites)))
        }
        let recent = history.items.filter { !$0.isFavorite }.prefix(Self.listedColors)
        if !recent.isEmpty {
            menu.addItem(.separator())
            menu.addItem(.sectionHeader(title: String(localized: "Recent Colors")))
            for saved in recent {
                menu.addItem(colorItem(saved, shortcut: nil))
                menu.addItem(deleteItem(saved))
            }
        }
        menu.addItem(.separator())
        menu.addItem(item(CommandID.organizeColors.name, action: #selector(organizeColors)))
        menu.addItem(
            item(String(localized: "Color Picker Settings…"), action: #selector(openSettings)))
    }

    private func item(_ title: String, action: Selector) -> NSMenuItem {
        let item = NSMenuItem(title: title, action: action, keyEquivalent: "")
        item.target = self
        return item
    }

    private func colorItem(_ saved: SavedColor, shortcut: Int?) -> NSMenuItem {
        let item = item(coordinator.formatted(saved.color), action: #selector(copyColor(_:)))
        item.representedObject = saved.id
        item.image = Self.swatch(saved.color)
        item.subtitle = saved.title
        if let shortcut {
            item.keyEquivalent = String(shortcut)
            item.keyEquivalentModifierMask = .command
        }
        return item
    }

    /// Shown in place of its colour while ⌥ is held, the way Finder offers its alternates.
    private func deleteItem(_ saved: SavedColor) -> NSMenuItem {
        let item = item(
            String(localized: "Delete \(coordinator.formatted(saved.color))"),
            action: #selector(deleteColor(_:)))
        item.representedObject = saved.id
        item.image = Self.swatch(saved.color)
        item.isAlternate = true
        item.keyEquivalentModifierMask = .option
        return item
    }

    private static func swatch(_ color: ColorValue) -> NSImage {
        let side = swatchSide
        return NSImage(size: NSSize(width: side, height: side), flipped: false) { rect in
            let circle = NSBezierPath(ovalIn: rect.insetBy(dx: 0.5, dy: 0.5))
            NSColor(srgbRed: color.red, green: color.green, blue: color.blue, alpha: color.alpha)
                .setFill()
            circle.fill()
            NSColor.separatorColor.setStroke()
            circle.lineWidth = 1
            circle.stroke()
            return true
        }
    }

    @objc private func pickColor() {
        Task { await coordinator.pickColor() }
    }

    @objc private func showFavorites() {
        coordinator.showLibrary(.favorites)
    }

    @objc private func organizeColors() {
        coordinator.showLibrary(.all)
    }

    @objc private func openSettings() {
        coordinator.openSettings()
    }

    @objc private func copyColor(_ sender: NSMenuItem) {
        guard let id = sender.representedObject as? UUID,
            let saved = coordinator.store.history.item(id: id)
        else { return }
        coordinator.copy(saved.color)
    }

    @objc private func deleteColor(_ sender: NSMenuItem) {
        guard let id = sender.representedObject as? UUID else { return }
        coordinator.store.remove([id])
        coordinator.report(String(localized: "Deleted color from history"))
    }
}
