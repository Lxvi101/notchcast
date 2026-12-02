import AppKit

/// The system colour panel on its wheel; the colour it holds when closed is the one picked.
@MainActor
final class ColorWheelController: NSObject {
    private let onPick: (ColorValue) -> Void
    private var closeObserver: NotificationToken?
    private var picked: ColorValue?

    init(onPick: @escaping (ColorValue) -> Void) {
        self.onPick = onPick
    }

    func show(startingAt color: ColorValue?) {
        let panel = NSColorPanel.shared
        panel.mode = .wheel
        panel.showsAlpha = true
        panel.isContinuous = true
        if let color {
            panel.color = NSColor(
                srgbRed: color.red, green: color.green, blue: color.blue, alpha: color.alpha)
        }
        picked = nil
        panel.setTarget(self)
        panel.setAction(#selector(colorChanged(_:)))
        let token = NotificationCenter.default.addObserver(
            forName: NSWindow.willCloseNotification, object: panel, queue: .main
        ) { [weak self] _ in
            Task { @MainActor in self?.finish() }
        }
        closeObserver = NotificationToken(token, center: .default)
        NSApp.activate()
        panel.makeKeyAndOrderFront(nil)
    }

    @objc private func colorChanged(_ sender: NSColorPanel) {
        picked = ColorSamplerService.colorValue(sender.color)
    }

    private func finish() {
        closeObserver = nil
        let panel = NSColorPanel.shared
        panel.setTarget(nil)
        panel.setAction(nil)
        guard let picked else { return }
        self.picked = nil
        onPick(picked)
    }
}
