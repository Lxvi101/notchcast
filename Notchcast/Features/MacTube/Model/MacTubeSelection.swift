import Foundation

/// A playlist pick typed as ranges, `1-12, 18, 24-30`, counted from one as the list shows them.
enum MacTubeSelection {
    /// Nil unless the whole text is ranges, so a title search is never mistaken for a pick.
    static func indices(fromRanges text: String, count: Int) -> IndexSet? {
        let joined = text.replacingOccurrences(
            of: #"\s*[-–—]\s*"#, with: "-", options: .regularExpression)
        let tokens = joined.split(whereSeparator: { $0 == "," || $0 == " " })
        guard !tokens.isEmpty, count > 0 else { return nil }
        var picked = IndexSet()
        for token in tokens {
            let bounds = token.split(separator: "-")
            let dashes = token.count { $0 == "-" }
            guard (1...2).contains(bounds.count), dashes == bounds.count - 1,
                let start = Int(bounds[0]), let end = Int(bounds[bounds.count - 1]),
                start >= 1, end >= 1
            else { return nil }
            let low = min(start, end)
            let high = min(max(start, end), count)
            guard low <= count else { continue }
            picked.insert(integersIn: (low - 1)..<high)
        }
        return picked.isEmpty ? nil : picked
    }
}
