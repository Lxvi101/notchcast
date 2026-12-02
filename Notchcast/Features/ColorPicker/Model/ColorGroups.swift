import Foundation

/// Group names are slash paths: `Work/Calendar` sits inside `Work`, and moves and goes with it.
enum ColorGroups {
    /// Trimmed segments with the empty ones dropped, so `" Work / /Calendar "` is `Work/Calendar`.
    static func normalize(_ name: String) -> String {
        name.split(separator: "/")
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
            .joined(separator: "/")
    }

    /// How a path reads in a section header or a menu row.
    static func display(_ group: String) -> String {
        group.split(separator: "/").joined(separator: " / ")
    }

    /// True for the group itself and every group nested inside it, never a mere name prefix.
    static func contains(_ group: String, _ candidate: String?) -> Bool {
        guard let candidate else { return false }
        return candidate == group || candidate.hasPrefix(group + "/")
    }

    /// Segment by segment, so a parent sorts directly ahead of its children.
    static func sorted(_ groups: some Sequence<String>) -> [String] {
        Set(groups).sorted { lhs, rhs in
            let left = lhs.split(separator: "/")
            let right = rhs.split(separator: "/")
            for (a, b) in zip(left, right) {
                let order = a.localizedStandardCompare(b)
                if order != .orderedSame { return order == .orderedAscending }
            }
            return left.count < right.count
        }
    }

    /// `to` with `from` swapped for it, keeping whatever nested path followed.
    static func renamed(_ group: String, from: String, to: String) -> String {
        guard contains(from, group) else { return group }
        return to + group.dropFirst(from.count)
    }

    /// A rename that would land a moved group on one that is not moving collides with it.
    static func isRenameTaken(_ groups: [String], from: String, to: String) -> Bool {
        let staying = Set(groups.filter { !contains(from, $0) })
        return groups.filter { contains(from, $0) }
            .contains { staying.contains(renamed($0, from: from, to: to)) }
    }
}
