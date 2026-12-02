import Foundation

/// Which text is a link MacTube may hand to yt-dlp: web addresses only, never credentials.
enum MacTubeURLPolicy {
    static func link(in text: String) -> URL? {
        let trimmed = text.trimmingCharacters(in: CharacterSet.whitespacesAndNewlines.union(["<", ">"]))
        guard !trimmed.isEmpty, !trimmed.contains(where: \.isWhitespace),
            let components = URLComponents(string: trimmed),
            let scheme = components.scheme?.lowercased(), scheme == "http" || scheme == "https",
            let host = components.host, host.contains("."),
            components.user == nil, components.password == nil,
            let url = components.url
        else { return nil }
        return url
    }
}
