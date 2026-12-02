import Foundation

/// Every saved colour and the rules for changing them; the store persists, this decides.
struct ColorHistory: Equatable, Sendable {
    /// Plain picks beyond this age out, oldest first; favourites and grouped colours never do.
    static let cap = 200

    /// Newest first, except that a favourite holds the place it was moved to.
    private(set) var items: [SavedColor]

    init(items: [SavedColor] = []) {
        self.items = items
    }

    /// One section of Organize Colors: favourites, then each group, then plain history.
    struct Section: Equatable, Sendable {
        enum Kind: Equatable, Sendable {
            case favorites
            case group(String)
            case history
        }

        let kind: Kind
        let items: [SavedColor]
    }

    var favorites: [SavedColor] { items.filter(\.isFavorite) }

    var groups: [String] { ColorGroups.sorted(items.compactMap(\.group)) }

    func item(id: SavedColor.ID) -> SavedColor? {
        items.first { $0.id == id }
    }

    /// Favourites are ungrouped ones only: a grouped favourite lists in its group with a star.
    func sections(matching matches: (SavedColor) -> Bool = { _ in true }) -> [Section] {
        let visible = items.filter(matches)
        var sections = [
            Section(kind: .favorites, items: visible.filter { $0.isFavorite && $0.group == nil })
        ]
        for group in groups {
            sections.append(Section(kind: .group(group), items: visible.filter { $0.group == group }))
        }
        sections.append(Section(kind: .history, items: visible.filter { !$0.isKept }))
        return sections.filter { !$0.items.isEmpty }
    }

    /// A repeat moves to the top keeping its title, star and group; a favourite keeps its place.
    @discardableResult
    mutating func record(_ color: ColorValue, at now: Date, favorite: Bool? = nil) -> SavedColor {
        let key = SavedColor(color: color, date: now).key
        let index = items.firstIndex { $0.key == key }
        let previous = index.map { items[$0] }
        let saved = SavedColor(
            id: previous?.id ?? UUID(), color: color, date: now, title: previous?.title,
            isFavorite: favorite ?? previous?.isFavorite ?? false, group: previous?.group)
        if let index, previous?.isFavorite == true {
            items[index] = saved
        } else {
            if let index { items.remove(at: index) }
            items.insert(saved, at: 0)
        }
        trim()
        return saved
    }

    mutating func remove(_ ids: Set<SavedColor.ID>) {
        items.removeAll { ids.contains($0.id) }
    }

    mutating func removeAll() {
        items = []
    }

    mutating func setFavorite(_ isFavorite: Bool, for ids: Set<SavedColor.ID>) {
        update(ids) { $0.isFavorite = isFavorite }
        trim()
    }

    mutating func setTitle(_ title: String, for id: SavedColor.ID) {
        let trimmed = title.trimmingCharacters(in: .whitespacesAndNewlines)
        update([id]) { $0.title = trimmed.isEmpty ? nil : trimmed }
    }

    /// Nil, or a name that normalises to nothing, takes the colours out of any group.
    mutating func setGroup(_ group: String?, for ids: Set<SavedColor.ID>) {
        let normalized = group.map(ColorGroups.normalize).flatMap { $0.isEmpty ? nil : $0 }
        update(ids) { $0.group = normalized }
        trim()
    }

    mutating func renameGroup(_ from: String, to: String) {
        let target = ColorGroups.normalize(to)
        guard !target.isEmpty else { return }
        for index in items.indices {
            guard let group = items[index].group, ColorGroups.contains(from, group) else { continue }
            items[index].group = ColorGroups.renamed(group, from: from, to: target)
        }
    }

    /// The colours stay in history; only the group, and every group inside it, goes.
    mutating func deleteGroup(_ group: String) {
        for index in items.indices where ColorGroups.contains(group, items[index].group) {
            items[index].group = nil
        }
        trim()
    }

    /// Swaps with the neighbouring ungrouped favourite, the order Favorites lists them in.
    mutating func moveFavorite(_ id: SavedColor.ID, up: Bool) {
        let favorites = items.indices.filter { items[$0].isFavorite && items[$0].group == nil }
        guard let position = favorites.firstIndex(where: { items[$0].id == id }) else { return }
        let target = position + (up ? -1 : 1)
        guard favorites.indices.contains(target) else { return }
        items.swapAt(favorites[position], favorites[target])
    }

    func canMoveFavorite(_ id: SavedColor.ID, up: Bool) -> Bool {
        let favorites = items.filter { $0.isFavorite && $0.group == nil }
        guard let position = favorites.firstIndex(where: { $0.id == id }) else { return false }
        return favorites.indices.contains(position + (up ? -1 : 1))
    }

    private mutating func update(_ ids: Set<SavedColor.ID>, _ change: (inout SavedColor) -> Void) {
        for index in items.indices where ids.contains(items[index].id) {
            change(&items[index])
        }
    }

    private mutating func trim() {
        let budget = max(Self.cap - items.filter(\.isKept).count, 0)
        var plain = 0
        items.removeAll { item in
            guard !item.isKept else { return false }
            plain += 1
            return plain > budget
        }
    }
}
