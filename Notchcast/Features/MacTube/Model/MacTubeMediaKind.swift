import Foundation

/// What a download keeps: the picture with its sound, or the sound alone.
enum MacTubeMediaKind: String, CaseIterable, Codable, Sendable {
    case video
    case audio

    var title: String {
        switch self {
        case .video: String(localized: "Video")
        case .audio: String(localized: "Audio")
        }
    }

    var sfSymbol: String {
        switch self {
        case .video: "play.rectangle.fill"
        case .audio: "music.note"
        }
    }
}
