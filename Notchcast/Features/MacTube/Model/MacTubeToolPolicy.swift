import Foundation

/// Where MacTube looks for its tools, and when it may update the copy it manages.
enum MacTubeToolPolicy {
    /// An app opened from Finder gets a bare PATH, so Homebrew's folders are searched by name.
    static let packageDirectories = ["/opt/homebrew/bin", "/usr/local/bin", "/opt/local/bin"]
    static let updateInterval: TimeInterval = 24 * 60 * 60
    static let releaseAsset = "yt-dlp_macos"
    static let checksumsAsset = "SHA2-256SUMS"
    static let jsRuntimes = ["deno", "node", "bun"]

    /// A chosen path wins, then the package managers, PATH, and Notchcast's own copy last.
    static func candidates(
        named name: String, custom: String?, path: String?, managed: String?
    ) -> [String] {
        var ordered: [String] = []
        if let custom, !custom.isEmpty { ordered.append((custom as NSString).expandingTildeInPath) }
        ordered += packageDirectories.map { $0 + "/" + name }
        for directory in (path ?? "").split(separator: ":") where !directory.isEmpty {
            ordered.append(directory + "/" + name)
        }
        if let managed { ordered.append(managed) }
        var seen = Set<String>()
        return ordered.filter { seen.insert($0).inserted }
    }

    static func resolve(
        named name: String, custom: String?, path: String?, managed: String?,
        isExecutable: (String) -> Bool
    ) -> String? {
        candidates(named: name, custom: custom, path: path, managed: managed).first(where: isExecutable)
    }

    /// The child's PATH: package folders first, so yt-dlp finds ffmpeg even when launched from Finder.
    static func searchPath(inherited: String?) -> String {
        let inherited = (inherited ?? "").split(separator: ":").map(String.init)
        var seen = Set<String>()
        return (packageDirectories + inherited).filter { !$0.isEmpty && seen.insert($0).inserted }
            .joined(separator: ":")
    }

    /// The `--js-runtimes` value for the runtime found: its name, then its path.
    static func runtimeArgument(path: String?) -> String? {
        guard let path, let name = jsRuntimes.first(where: { path.hasSuffix("/" + $0) }) else {
            return nil
        }
        return name + ":" + path
    }

    /// `SHA2-256SUMS` lists `<hex>  <file>` per line; the asset's own line is its checksum.
    static func checksum(for asset: String, in sums: String) -> String? {
        for line in sums.split(whereSeparator: \.isNewline) {
            let fields = line.split(separator: " ", omittingEmptySubsequences: true)
            guard fields.count == 2, fields[1].trimmingCharacters(in: ["*"]) == asset else { continue }
            let hex = fields[0].lowercased()
            guard hex.count == 64, hex.allSatisfy(\.isHexDigit) else { return nil }
            return hex
        }
        return nil
    }

    static func isUpdateDue(lastCheck: Date?, now: Date) -> Bool {
        guard let lastCheck else { return true }
        return now.timeIntervalSince(lastCheck) >= updateInterval || now < lastCheck
    }

    /// `ffmpeg version 7.1.1 Copyright…` reads as `7.1.1`.
    static func ffmpegVersion(fromBanner banner: String) -> String? {
        let words = banner.split(separator: " ")
        guard words.count >= 3, words[0] == "ffmpeg", words[1] == "version" else { return nil }
        return String(words[2])
    }
}
