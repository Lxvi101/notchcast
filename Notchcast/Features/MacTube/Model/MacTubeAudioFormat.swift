import Foundation

/// The container an audio download ends in; `original` keeps the source stream untouched.
enum MacTubeAudioFormat: String, CaseIterable, Codable, Sendable {
    case mp3
    case m4a
    case opus
    case flac
    case original

    var title: String {
        switch self {
        case .original: String(localized: "Original")
        default: rawValue.uppercased()
        }
    }

    /// yt-dlp's `--audio-format` value: `best` converts nothing.
    var extractionFormat: String { self == .original ? "best" : rawValue }

    var needsConversion: Bool { self != .original }
}
