import Foundation

/// Everything one download needs that the item itself does not say.
struct MacTubeRequest: Codable, Sendable, Equatable {
    var kind: MacTubeMediaKind
    var quality: MacTubeQuality
    var audioFormat: MacTubeAudioFormat
    var usesChromeSignIn: Bool

    /// The format half of a history row: `1080p`, `MP3`.
    var formatTitle: String { kind == .video ? quality.title : audioFormat.title }
}
