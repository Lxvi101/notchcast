import Foundation

/// One item in the download queue, from waiting for a slot to finished or given up.
struct MacTubeJob: Codable, Sendable, Equatable, Identifiable {
    enum Status: String, Codable, Sendable {
        case queued
        case downloading
        case paused
        case processing
        case completed
        case failed
        case cancelled
    }

    let id: UUID
    let video: MacTubeVideo
    var request: MacTubeRequest
    var status: Status = .queued
    var fraction = 0.0
    var speed: String?
    var eta: String?
    var outputPath: String?
    var failure: MacTubeFailure?

    /// A process exists for it: running, stopped by Pause, or finishing its files.
    var isRunning: Bool { status == .downloading || status == .paused || status == .processing }

    var isActive: Bool { status == .queued || isRunning }

    var canRetry: Bool {
        status == .cancelled || (status == .failed && failure?.isRetryable != false)
    }
}
