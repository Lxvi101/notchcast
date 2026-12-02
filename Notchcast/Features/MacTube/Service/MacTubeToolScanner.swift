import Foundation

/// Finds yt-dlp, ffmpeg and a JavaScript runtime on this Mac, and asks each for its version.
enum MacTubeToolScanner {
    /// Where Notchcast keeps the yt-dlp it downloads itself, apart from any package manager's.
    static func managedDirectory() -> URL {
        AppPaths.applicationSupport().appending(path: "MacTube/bin", directoryHint: .isDirectory)
    }

    static func managedExecutable(in directory: URL) -> URL {
        directory.appending(path: "yt-dlp", directoryHint: .notDirectory)
    }

    /// The environment every MacTube child runs in: PATH that finds Homebrew, and unbuffered output.
    static func environment() -> [String: String] {
        var environment = ProcessInfo.processInfo.environment
        environment["PATH"] = MacTubeToolPolicy.searchPath(inherited: environment["PATH"])
        environment["PYTHONUNBUFFERED"] = "1"
        return environment
    }

    @concurrent static func scan(
        customYtDlp: String?, customFFmpeg: String?, managedDirectory: URL
    ) async -> MacTubeTools {
        let path = ProcessInfo.processInfo.environment["PATH"]
        let managed = managedExecutable(in: managedDirectory).path
        let isExecutable = { FileManager.default.isExecutableFile(atPath: $0) }
        var tools = MacTubeTools()
        tools.ytDlpPath = MacTubeToolPolicy.resolve(
            named: "yt-dlp", custom: customYtDlp, path: path, managed: managed, isExecutable: isExecutable)
        tools.ytDlpIsManaged = tools.ytDlpPath == managed
        tools.ffmpegPath = MacTubeToolPolicy.resolve(
            named: "ffmpeg", custom: customFFmpeg, path: path, managed: nil, isExecutable: isExecutable)
        tools.jsRuntimePath = MacTubeToolPolicy.jsRuntimes.lazy.compactMap {
            MacTubeToolPolicy.resolve(named: $0, custom: nil, path: path, managed: nil, isExecutable: isExecutable)
        }.first
        tools.brewPath = MacTubeToolPolicy.resolve(
            named: "brew", custom: nil, path: nil, managed: nil, isExecutable: isExecutable)
        let ytDlpPath = tools.ytDlpPath
        let ffmpegPath = tools.ffmpegPath
        async let ytDlpVersion = version(of: ytDlpPath, arguments: ["--version"])
        async let ffmpegBanner = version(of: ffmpegPath, arguments: ["-version"])
        tools.ytDlpVersion = await ytDlpVersion
        tools.ffmpegVersion = await ffmpegBanner.flatMap(MacTubeToolPolicy.ffmpegVersion(fromBanner:))
        tools.scannedAt = .now
        // A file that will not run is no tool at all; the pane then offers to install one.
        if tools.ytDlpPath != nil, tools.ytDlpVersion == nil {
            tools.problem = String(localized: "The yt-dlp found at \(tools.ytDlpPath ?? "") doesn’t run.")
            tools.ytDlpPath = nil
            tools.ytDlpIsManaged = false
        }
        return tools
    }

    /// The first line the tool prints, or nil when it does not start or fails.
    @concurrent private static func version(of executable: String?, arguments: [String]) async -> String? {
        guard let executable,
            let result = await MacTubeProcess.run(
                executable: executable, arguments: arguments, environment: environment()),
            result.succeeded
        else { return nil }
        let line = result.output.split(whereSeparator: \.isNewline).first
        return line.map { String($0).trimmingCharacters(in: .whitespaces) }
    }
}
