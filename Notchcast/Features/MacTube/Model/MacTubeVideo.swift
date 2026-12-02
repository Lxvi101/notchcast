import Foundation

/// One downloadable item, as yt-dlp described it; a playlist's entries carry their place in it.
struct MacTubeVideo: Codable, Sendable, Hashable, Identifiable {
    let id: String
    let title: String
    let uploader: String
    let duration: Double?
    let pageURL: String
    var playlistTitle: String?
    var playlistIndex: Int?

    /// `1:05` or `1:02:05`; nil when the site gives no length, as a live stream does.
    var durationText: String? {
        guard let duration, duration > 0 else { return nil }
        let total = Int(duration.rounded())
        let hours = total / 3600
        let minutes = total % 3600 / 60
        let seconds = total % 60
        guard hours > 0 else { return String(format: "%d:%02d", minutes, seconds) }
        return String(format: "%d:%02d:%02d", hours, minutes, seconds)
    }

    /// The site's host, for an entry whose uploader yt-dlp could not name.
    var host: String {
        URL(string: pageURL)?.host()?.replacingOccurrences(of: "www.", with: "") ?? pageURL
    }
}
