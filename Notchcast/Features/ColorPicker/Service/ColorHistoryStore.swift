import Foundation
import os

/// Color Picker's saved colours: a JSON file beside the calculator's history, read on first use.
@MainActor
@Observable
final class ColorHistoryStore {
    private static let logger = Logger(subsystem: "com.notchcast", category: "ColorPicker")

    private let fileURL: URL
    private let now: () -> Date

    private(set) var history: ColorHistory

    init(
        fileURL: URL = AppPaths.applicationSupport().appending(path: "color-history.json"),
        now: @escaping () -> Date = Date.init
    ) {
        self.fileURL = fileURL
        self.now = now
        history = Self.stored(at: fileURL)
    }

    @discardableResult
    func record(_ color: ColorValue, favorite: Bool? = nil) -> SavedColor {
        let saved = history.record(color, at: now(), favorite: favorite)
        persist()
        return saved
    }

    func record(_ colors: [ColorValue]) {
        let date = now()
        // Oldest first, so the list keeps the order it was copied in with the first on top.
        for (offset, color) in colors.enumerated().reversed() {
            history.record(color, at: date.addingTimeInterval(-Double(offset) / 1000))
        }
        persist()
    }

    func remove(_ ids: Set<SavedColor.ID>) { change { $0.remove(ids) } }

    func removeAll() { change { $0.removeAll() } }

    func setFavorite(_ isFavorite: Bool, for ids: Set<SavedColor.ID>) {
        change { $0.setFavorite(isFavorite, for: ids) }
    }

    func setTitle(_ title: String, for id: SavedColor.ID) { change { $0.setTitle(title, for: id) } }

    func setGroup(_ group: String?, for ids: Set<SavedColor.ID>) {
        change { $0.setGroup(group, for: ids) }
    }

    func renameGroup(_ from: String, to: String) { change { $0.renameGroup(from, to: to) } }

    func deleteGroup(_ group: String) { change { $0.deleteGroup(group) } }

    func moveFavorite(_ id: SavedColor.ID, up: Bool) { change { $0.moveFavorite(id, up: up) } }

    private func change(_ edit: (inout ColorHistory) -> Void) {
        var next = history
        edit(&next)
        guard next != history else { return }
        history = next
        persist()
    }

    private static func stored(at url: URL) -> ColorHistory {
        guard let data = try? Data(contentsOf: url) else { return ColorHistory() }
        do {
            return ColorHistory(items: try JSONDecoder().decode([SavedColor].self, from: data))
        } catch {
            logger.error("Color history unreadable: \(String(describing: error), privacy: .public)")
            return ColorHistory()
        }
    }

    private func persist() {
        do {
            try FileManager.default.createDirectory(
                at: fileURL.deletingLastPathComponent(), withIntermediateDirectories: true)
            try JSONEncoder().encode(history.items).write(to: fileURL, options: .atomic)
        } catch {
            Self.logger.error(
                "Saving color history failed: \(String(describing: error), privacy: .public)")
        }
    }
}
