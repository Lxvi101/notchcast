import Foundation

/// What one line of yt-dlp's output changed about a download.
enum MacTubeProgressEvent: Sendable, Equatable {
    /// `fraction` covers every stream the download merges, so it never runs backwards.
    case downloading(fraction: Double, speed: String?, eta: String?)
    case processing
    case finished(path: String)
}

/// Turns yt-dlp's stdout into progress across all of a download's streams.
struct MacTubeOutputParser: Sendable {
    static let progressTag = "NCMT"
    static let doneTag = "NCMT_DONE"

    /// The `--progress-template` and `--print` values whose lines this parser reads.
    static let progressTemplate =
        "download:\(progressTag)|%(progress._percent_str)s|%(progress._speed_str)s|%(progress._eta_str)s"
    static let doneTemplate = "after_move:\(doneTag)|%(filepath)s"

    private static let processingMarkers = [
        "[Merger]", "[ExtractAudio]", "[Metadata]", "[EmbedThumbnail]", "[VideoRemuxer]",
        "[VideoConvertor]", "[ModifyChapters]", "[SponsorBlock]", "[FixupM3u8]", "[FixupM4a]"
    ]

    /// How many streams the chosen format joins: `137+251` is two, merged once both arrive.
    private var streamCount = 1
    private var streamIndex = -1
    private var lastFraction = 0.0

    mutating func consume(_ line: String) -> MacTubeProgressEvent? {
        if line.hasPrefix(Self.doneTag + "|") {
            return .finished(path: String(line.dropFirst(Self.doneTag.count + 1)))
        }
        if line.hasPrefix(Self.progressTag + "|") { return progress(line) }
        if line.hasPrefix("[info]"), let range = line.range(of: "format(s): ") {
            let selection = line[range.upperBound...].split(separator: " ").first ?? ""
            streamCount = max(1, selection.split(separator: "+").count)
            streamIndex = -1
            return nil
        }
        if line.hasPrefix("[download] Destination:") {
            streamIndex = min(streamIndex + 1, streamCount - 1)
            return nil
        }
        if Self.processingMarkers.contains(where: line.hasPrefix) { return .processing }
        return nil
    }

    private mutating func progress(_ line: String) -> MacTubeProgressEvent? {
        let fields = line.split(separator: "|", omittingEmptySubsequences: false).dropFirst()
            .map { $0.trimmingCharacters(in: .whitespaces) }
        guard let percentText = fields.first,
            let percent = Double(percentText.replacingOccurrences(of: "%", with: ""))
        else { return nil }
        let stream = Double(max(streamIndex, 0))
        let overall = (stream + min(max(percent, 0), 100) / 100) / Double(streamCount)
        lastFraction = max(lastFraction, min(overall, 1))
        return .downloading(
            fraction: lastFraction, speed: Self.reading(fields.dropFirst().first),
            eta: Self.reading(fields.dropFirst(2).first))
    }

    /// yt-dlp prints `Unknown` or `NA` while it can't tell yet; those read as nothing.
    private static func reading(_ field: String?) -> String? {
        guard let field, !field.isEmpty, !field.hasPrefix("Unknown"), field != "NA", field != "N/A"
        else { return nil }
        return field
    }
}
