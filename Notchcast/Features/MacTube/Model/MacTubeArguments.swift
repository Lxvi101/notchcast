import Foundation

/// The yt-dlp command lines the downloader runs, built from plain values so each flag is testable.
enum MacTubeArguments {
    /// Machine facts and preferences shared by every download.
    struct Environment: Sendable, Equatable {
        var outputFolder: String
        var embedsMetadata: Bool
        var embedsThumbnail: Bool
        var removesSponsors: Bool
        /// Nil without ffmpeg: nothing can be merged, converted or embedded then.
        var ffmpegPath: String?
        /// `RUNTIME:PATH` for `--js-runtimes`, which YouTube's player challenges need.
        var jsRuntime: String?
    }

    static func metadata(url: URL, usesChromeSignIn: Bool, jsRuntime: String?) -> [String] {
        var arguments = ["--dump-single-json", "--flat-playlist", "--no-warnings"]
        arguments += runtimeArguments(jsRuntime)
        if usesChromeSignIn { arguments += chromeArguments }
        return arguments + ["--", url.absoluteString]
    }

    /// A new download replaces a file already saved under its name, rather than yt-dlp reporting it
    /// as done; a retry (`resumesPartialFile`) keeps the partial file and continues it.
    static func download(
        _ video: MacTubeVideo, request: MacTubeRequest, environment: Environment, resumesPartialFile: Bool = false
    ) -> [String] {
        var arguments = [
            "--newline", "--no-quiet", "--progress", "--no-mtime", "--windows-filenames",
            resumesPartialFile ? "--continue" : "--force-overwrites",
            "--progress-template", MacTubeOutputParser.progressTemplate,
            "--print", MacTubeOutputParser.doneTemplate,
            "-o", outputTemplate(folder: environment.outputFolder, video: video)
        ]
        let merges = environment.ffmpegPath != nil
        if let ffmpeg = environment.ffmpegPath { arguments += ["--ffmpeg-location", ffmpeg] }
        arguments += runtimeArguments(environment.jsRuntime)
        switch request.kind {
        case .video:
            arguments += ["-f", formatSelector(request.quality, merges: merges)]
            if merges { arguments += ["--merge-output-format", "mp4", "--remux-video", "mp4"] }
        case .audio where merges:
            arguments += [
                "-x", "--audio-format", request.audioFormat.extractionFormat, "--audio-quality", "0"
            ]
        case .audio:
            arguments += ["-f", "ba[ext=m4a]/ba/b"]
        }
        if merges {
            if environment.embedsMetadata { arguments.append("--embed-metadata") }
            if environment.embedsThumbnail { arguments.append("--embed-thumbnail") }
            if environment.removesSponsors {
                arguments += ["--sponsorblock-remove", "sponsor,selfpromo,interaction"]
            }
        }
        if request.usesChromeSignIn { arguments += chromeArguments }
        return arguments + ["--no-playlist", "--", video.pageURL]
    }

    /// Never above the ceiling: a missing 720p falls to 480p rather than up to 1080p.
    static func formatSelector(_ quality: MacTubeQuality, merges: Bool) -> String {
        guard let height = quality.maximumHeight else { return merges ? "bv*+ba/b" : "b" }
        let single = "b[height<=\(height)]"
        return merges ? "bv*[height<=\(height)]+ba/\(single)" : single
    }

    /// `<folder>/[<playlist>/][NNN - ]<title> [<id>].<ext>`; the id keeps same titles apart.
    static func outputTemplate(folder: String, video: MacTubeVideo) -> String {
        var directory = URL(filePath: folder, directoryHint: .isDirectory)
        if let playlist = video.playlistTitle {
            directory.append(path: safeFolderName(playlist), directoryHint: .isDirectory)
        }
        let prefix = video.playlistIndex.map { String(format: "%03d - ", $0) } ?? ""
        return directory.appending(path: prefix + "%(title)s [%(id)s].%(ext)s").path
    }

    /// A playlist's name becomes one folder, so it can never climb out of the output folder.
    static func safeFolderName(_ name: String) -> String {
        let forbidden: Set<Character> = ["/", "\\", ":", "*", "?", "\"", "<", ">", "|"]
        let cleaned = String(name.map { forbidden.contains($0) || $0.isNewline ? "_" : $0 })
            .unicodeScalars.map { CharacterSet.controlCharacters.contains($0) ? "_" : String($0) }
            .joined()
            .trimmingCharacters(in: .whitespaces)
            .trimmingCharacters(in: CharacterSet(charactersIn: "."))
        guard !cleaned.isEmpty else { return String(localized: "Playlist") }
        return cleaned.count > 120 ? String(cleaned.prefix(120)) : cleaned
    }

    private static let chromeArguments = ["--cookies-from-browser", "chrome"]

    private static func runtimeArguments(_ runtime: String?) -> [String] {
        runtime.map { ["--js-runtimes", $0] } ?? []
    }
}
