import Foundation

/// How Notchcast invokes the Skills CLI through npx. Pure: every path check is handed in.
enum SkillsCommandLine {
    /// Each run resolves `skills@latest`, about 8 MB on a cold cache, before it does anything.
    static let mutatingTimeout: Duration = .seconds(5 * 60)
    /// Enough of the CLI's own words to explain a failure without flooding a dialog.
    static let outputLimit = 500

    static func installArguments(source: String, skillID: String, agentIDs: [String]) -> [String] {
        var arguments = ["add", "\(source)@\(skillID)", "-g"]
        if !agentIDs.isEmpty { arguments += ["-a"] + agentIDs }
        return arguments + ["-y"]
    }

    static func removeArguments(name: String, agentIDs: [String]) -> [String] {
        ["remove", name, "-g", "-a"] + agentIDs + ["-y"]
    }

    /// npx's own flags first: `-y` answers its install prompt, which nobody could see.
    static func npxArguments(_ cliArguments: [String]) -> [String] {
        ["-y", "skills@latest"] + cliArguments
    }

    static func environment(
        base: [String: String], path: String, disablesTelemetry: Bool
    ) -> [String: String] {
        var environment = base
        environment["PATH"] = path
        if disablesTelemetry { environment["DISABLE_TELEMETRY"] = "1" }
        environment["NO_COLOR"] = "1"
        return environment
    }

    /// `~` and `~/…` expanded; empty means automatic detection.
    static func expandedCustomPath(_ raw: String, home: String) -> String? {
        let trimmed = raw.trimmingCharacters(in: .whitespaces)
        guard !trimmed.isEmpty else { return nil }
        if trimmed == "~" { return home }
        if trimmed.hasPrefix("~/") { return (home as NSString).appendingPathComponent(String(trimmed.dropFirst(2))) }
        return trimmed
    }

    /// A custom path must name an executable called `npx`, so a typo is caught before a run.
    static func isUsableCustomNpx(_ path: String, isExecutableFile: (String) -> Bool) -> Bool {
        (path as NSString).lastPathComponent == "npx" && isExecutableFile(path)
    }

    /// A GUI app inherits no shell PATH, so the toolchain folders node installs into are searched
    /// explicitly: version managers newest first, then standalone runtimes, Homebrew and the system.
    static func searchPath(
        home: String, environment: [String: String], customNpx: String?,
        listDirectory: (String) -> [String], exists: (String) -> Bool
    ) -> [String] {
        func join(_ base: String, _ path: String) -> String {
            (base as NSString).appendingPathComponent(path)
        }
        let dataHome = environment["XDG_DATA_HOME"].flatMap { $0.isEmpty ? nil : $0 } ?? join(home, ".local/share")
        var versioned: [(path: String, version: String)] = []
        let nvm = join(home, ".nvm/versions/node")
        versioned += listDirectory(nvm).map { (join(nvm, $0 + "/bin"), $0) }
        let fnmBase = [join(dataHome, "fnm"), join(home, ".fnm"), join(home, "Library/Application Support/fnm")]
            .first(where: exists) ?? join(dataHome, "fnm")
        let fnm = join(fnmBase, "node-versions")
        versioned += listDirectory(fnm).map { (join(fnm, $0 + "/installation/bin"), $0) }
        let managers = versioned.filter { exists($0.path) }
            .sorted { $0.version.compare($1.version, options: .numeric) == .orderedDescending }
            .map(\.path)
        let shims = [
            join(home, ".n/bin"), join(home, ".volta/bin"), join(dataHome, "mise/shims"),
            join(home, ".asdf/shims"), join(home, ".bun/bin"), join(home, ".nix-profile/bin"),
            "/etc/profiles/per-user/\((home as NSString).lastPathComponent)/bin",
            "/run/current-system/sw/bin", "/nix/var/nix/profiles/default/bin"
        ].filter(exists)
        let homebrewNode = listDirectory("/opt/homebrew/opt").filter { $0.hasPrefix("node@") }
            .sorted { $0.compare($1, options: .numeric) == .orderedDescending }
            .map { "/opt/homebrew/opt/\($0)/bin" }
            .filter { exists(join($0, "node")) }
        let system = [
            "/opt/homebrew/bin", "/opt/homebrew/lib/node_modules/.bin", "/usr/local/bin", "/usr/bin",
            "/bin", join(home, ".npm/bin"), join(home, ".yarn/bin"), join(home, ".npm-global/bin")
        ]
        let custom = customNpx.map { [($0 as NSString).deletingLastPathComponent] } ?? []
        let inherited = (environment["PATH"] ?? "").split(separator: ":").map(String.init)
        var seen = Set<String>()
        return (custom + managers + shims + homebrewNode + system + inherited)
            .filter { !$0.isEmpty && seen.insert($0).inserted }
    }

    /// The first `npx` along `path`, or the custom one when it is usable.
    static func resolveNpx(
        customNpx: String?, searchPath: [String], isExecutableFile: (String) -> Bool
    ) -> String? {
        if let customNpx { return isUsableCustomNpx(customNpx, isExecutableFile: isExecutableFile) ? customNpx : nil }
        return searchPath.lazy.map { ($0 as NSString).appendingPathComponent("npx") }.first(where: isExecutableFile)
    }

    /// Colour and cursor escapes, which the CLI prints even into a pipe.
    static func strippingEscapes(_ text: String) -> String {
        text.replacingOccurrences(
            of: "\u{1B}(\\[[0-9;?]*[ -/]*[@-~]|\\][^\u{07}\u{1B}]*(\u{07}|\u{1B}\\\\)|[@-Z\\\\-_])", with: "",
            options: .regularExpression
        )
        .replacingOccurrences(of: "\r", with: "")
    }

    /// The tail of what the CLI printed, which is where it states why it failed.
    static func failureExcerpt(standardOutput: String, standardError: String) -> String {
        let combined = [standardOutput, standardError]
            .map { strippingEscapes($0).trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
            .joined(separator: "\n")
        guard combined.count > outputLimit else { return combined }
        return "…" + combined.suffix(outputLimit)
    }

    /// The display names of the agents a verified install can be removed from by the CLI alone.
    static let removableAgents: Set<String> = ["Codex", "Claude Code"]
}
