import Foundation

/// Why a lookup or download stopped, sorted so the reader is told what can actually help.
struct MacTubeFailure: Error, Codable, Sendable, Equatable {
    enum Kind: String, Codable, Sendable {
        case signInRequired
        case drmProtected
        case noCompatibleFormat
        case needsFFmpeg
        case interrupted
        case other
    }

    let kind: Kind
    let message: String

    var title: String {
        switch kind {
        case .signInRequired: String(localized: "Sign-in required")
        case .drmProtected: String(localized: "DRM-protected video")
        case .noCompatibleFormat: String(localized: "No compatible format")
        case .needsFFmpeg: String(localized: "ffmpeg is needed")
        case .interrupted: String(localized: "Interrupted")
        case .other: String(localized: "Download failed")
        }
    }

    /// Retrying a DRM failure changes nothing, so it is the one kind with no Retry.
    var isRetryable: Bool { kind != .drmProtected }

    static let interrupted = MacTubeFailure(
        kind: .interrupted, message: String(localized: "Notchcast quit before this download finished."))

    static func needsFFmpeg(for format: MacTubeAudioFormat) -> MacTubeFailure {
        MacTubeFailure(
            kind: .needsFFmpeg,
            message: String(
                localized: "Saving audio as \(format.title) needs ffmpeg. Install it, or choose Original."))
    }

    /// `errorText` is yt-dlp's stderr tail; its last `ERROR:` line, else last line, is the cause.
    static func classify(_ errorText: String, usedChromeSignIn: Bool) -> MacTubeFailure {
        let cause = lastError(in: errorText)
        let lower = cause.lowercased()
        if drmMarkers.contains(where: lower.contains) {
            return MacTubeFailure(
                kind: .drmProtected,
                message: String(localized: "This video is DRM-protected, so yt-dlp can’t save it."))
        }
        if signInMarkers.contains(where: lower.contains) {
            let message =
                usedChromeSignIn
                ? String(
                    localized: "Chrome’s sign-in couldn’t open this video. Play it in Chrome, then try again.")
                : String(localized: "This video needs you to be signed in. Try again with Chrome sign-in.")
            return MacTubeFailure(kind: .signInRequired, message: message)
        }
        if formatMarkers.contains(where: lower.contains) {
            return MacTubeFailure(
                kind: .noCompatibleFormat,
                message: String(
                    localized: "No stream matched that quality. Try Best Available or Original audio."))
        }
        return MacTubeFailure(kind: .other, message: cause.isEmpty ? String(localized: "yt-dlp stopped.") : cause)
    }

    private static let drmMarkers = [
        "drm protected", "drm-protected", "protected by drm", "this video is drm", "widevine"
    ]
    private static let signInMarkers = [
        "sign in", "login required", "authentication required", "this video is private",
        "private video", "members-only", "members only", "confirm your age", "age-restricted",
        "age restricted", "cookies are required", "use --cookies"
    ]
    private static let formatMarkers = [
        "requested format is not available", "no video formats found", "no compatible formats",
        "no formats found", "only images are available", "no downloadable formats"
    ]

    /// Drops yt-dlp's `ERROR: [site] id:` lead-in, which names its machinery rather than the cause.
    static func lastError(in text: String) -> String {
        let lines = text.split(whereSeparator: \.isNewline).map {
            $0.trimmingCharacters(in: .whitespaces)
        }
        guard let line = lines.last(where: { $0.hasPrefix("ERROR:") }) ?? lines.last(where: { !$0.isEmpty })
        else { return "" }
        var cause = Substring(line)
        if cause.hasPrefix("ERROR:") { cause = cause.dropFirst("ERROR:".count) }
        cause = cause.drop(while: \.isWhitespace)
        if cause.hasPrefix("["), let close = cause.firstIndex(of: "]") {
            cause = cause[cause.index(after: close)...].drop(while: \.isWhitespace)
            if let colon = cause.range(of: ": "), !cause[..<colon.lowerBound].contains(" ") {
                cause = cause[colon.upperBound...]
            }
        }
        return String(cause)
    }
}
