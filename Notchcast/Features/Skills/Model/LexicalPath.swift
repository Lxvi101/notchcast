import Foundation

/// Paths compared by spelling alone; unlike `standardizingPath` it never drops `/private`.
enum LexicalPath {
    /// Absolute, with `.`, `..` and repeated or trailing slashes resolved.
    static func normalized(_ path: String) -> String {
        var parts: [Substring] = []
        for part in path.split(separator: "/") {
            if part == "." { continue }
            if part == ".." {
                if !parts.isEmpty { parts.removeLast() }
                continue
            }
            parts.append(part)
        }
        return "/" + parts.joined(separator: "/")
    }

    static func isInside(_ path: String, _ base: String) -> Bool {
        let path = normalized(path)
        let base = normalized(base)
        return path == base || path.hasPrefix(base == "/" ? "/" : base + "/")
    }
}
