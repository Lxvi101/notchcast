import Foundation

/// A choice on the Download screen; for a playlist, the video and audio rows take every item.
enum MacTubeLinkRow: Identifiable, Equatable {
    case install
    case video(MacTubeQuality)
    case audio(MacTubeAudioFormat)
    case pickVideos(count: Int)
    case retry(chromeSignIn: Bool)
    case showDownloads(active: Int)

    var id: String {
        switch self {
        case .install: "install"
        case .video(let quality): "video-" + quality.rawValue
        case .audio(let format): "audio-" + format.rawValue
        case .pickVideos: "pick"
        case .retry(let chromeSignIn): chromeSignIn ? "retry-chrome" : "retry"
        case .showDownloads: "downloads"
        }
    }

    var primaryActionTitle: String {
        switch self {
        case .install: String(localized: "Install yt-dlp")
        case .video, .audio: String(localized: "Download")
        case .pickVideos: String(localized: "Choose Videos")
        case .retry(let chromeSignIn):
            chromeSignIn ? String(localized: "Try with Chrome Sign-In") : String(localized: "Try Again")
        case .showDownloads: String(localized: "Show Downloads")
        }
    }
}
