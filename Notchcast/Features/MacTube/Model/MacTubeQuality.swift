import Foundation

/// A video's height ceiling; yt-dlp picks the best stream at or below it, never above.
enum MacTubeQuality: String, CaseIterable, Codable, Sendable {
    case best = "best"
    case uhd = "2160"
    case qhd = "1440"
    case fullHD = "1080"
    case hd = "720"
    case sd = "480"

    var maximumHeight: Int? { Int(rawValue) }

    var title: String {
        switch self {
        case .best: String(localized: "Best Available")
        case .uhd: "4K"
        default: rawValue + "p"
        }
    }
}
