import Foundation

/// The command-line tools MacTube found, mirrored to Settings so its pane can show and fix them.
struct MacTubeTools: Codable, Sendable, Equatable {
    enum Activity: String, Codable, Sendable {
        case idle
        case scanning
        case installing
        case updating
    }

    var ytDlpPath: String?
    var ytDlpVersion: String?
    /// True for the copy Notchcast downloaded itself, the only one it updates.
    var ytDlpIsManaged = false
    var ffmpegPath: String?
    var ffmpegVersion: String?
    /// `deno`, `node` or `bun`, which yt-dlp runs to answer YouTube's player challenges.
    var jsRuntimePath: String?
    var brewPath: String?
    var activity = Activity.idle
    /// The last install, update or scan problem, cleared by the next attempt.
    var problem: String?
    /// Nil until the first scan, so a pane can tell "not looked" from "not found".
    var scannedAt: Date?

    var hasYtDlp: Bool { ytDlpPath != nil }
    var hasFFmpeg: Bool { ffmpegPath != nil }
}
