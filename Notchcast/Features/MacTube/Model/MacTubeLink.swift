import Foundation

/// What a link resolved to: one video, or a playlist's entries in the site's order.
struct MacTubeLink: Sendable, Equatable {
    enum ParseError: Error, Equatable {
        case unreadable
        case empty
    }

    /// The playlist's name; nil for a single video.
    let playlistTitle: String?
    let videos: [MacTubeVideo]

    var isPlaylist: Bool { playlistTitle != nil }

    /// Reads `--dump-single-json --flat-playlist`, whose entries are stubs rather than full records.
    static func parse(_ data: Data, requested: URL) throws(ParseError) -> MacTubeLink {
        guard let root = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] else {
            throw .unreadable
        }
        guard let entries = root["entries"] as? [Any] else {
            guard let video = video(from: root, requested: requested, playlist: nil) else { throw .empty }
            return MacTubeLink(playlistTitle: nil, videos: [video])
        }
        let title = nonEmpty(root["title"]) ?? String(localized: "Playlist")
        let videos = entries.enumerated().compactMap { offset, entry -> MacTubeVideo? in
            guard let record = entry as? [String: Any] else { return nil }
            return video(from: record, requested: requested, playlist: (title, offset + 1))
        }
        guard !videos.isEmpty else { throw .empty }
        return MacTubeLink(playlistTitle: title, videos: videos)
    }

    private static func video(
        from record: [String: Any], requested: URL, playlist: (title: String, index: Int)?
    ) -> MacTubeVideo? {
        guard let id = nonEmpty(record["id"]) else { return nil }
        return MacTubeVideo(
            id: id,
            title: nonEmpty(record["title"]) ?? String(localized: "Untitled video"),
            uploader: nonEmpty(record["uploader"]) ?? nonEmpty(record["channel"]) ?? "",
            duration: (record["duration"] as? NSNumber)?.doubleValue,
            pageURL: pageURL(of: record, id: id) ?? requested.absoluteString,
            playlistTitle: playlist?.title, playlistIndex: playlist?.index)
    }

    /// A flat YouTube entry may carry only its id as `url`, which yt-dlp itself expands this way.
    private static func pageURL(of record: [String: Any], id: String) -> String? {
        for key in ["webpage_url", "url"] {
            guard let value = nonEmpty(record[key]) else { continue }
            if value.hasPrefix("http://") || value.hasPrefix("https://") { return value }
        }
        guard nonEmpty(record["ie_key"]) == "Youtube" else { return nil }
        return "https://www.youtube.com/watch?v=" + id
    }

    private static func nonEmpty(_ value: Any?) -> String? {
        guard let text = (value as? String)?.trimmingCharacters(in: .whitespacesAndNewlines),
            !text.isEmpty
        else { return nil }
        return text
    }
}
