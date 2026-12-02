import Foundation

/// How a queued job reads in its row: what it is doing now, and the one number worth a glance.
enum MacTubeJobText {
    static func status(of job: MacTubeJob) -> String {
        switch job.status {
        case .queued: String(localized: "Waiting for a free slot")
        case .downloading:
            [job.speed, job.eta.map { String(localized: "\($0) left") }].compactMap { $0 }.joined(separator: " · ")
                .nonEmpty ?? String(localized: "Connecting…")
        case .paused: String(localized: "Paused")
        case .processing: String(localized: "Finishing the file…")
        case .completed: String(localized: "Downloaded")
        case .failed: job.failure?.message ?? String(localized: "Download failed")
        case .cancelled: String(localized: "Cancelled")
        }
    }

    static func trailing(of job: MacTubeJob) -> String? {
        switch job.status {
        case .downloading, .paused: job.fraction.formatted(.percent.precision(.fractionLength(0)))
        case .failed: job.failure?.title
        case .queued, .processing, .completed, .cancelled: job.request.formatTitle
        }
    }
}

private extension String {
    var nonEmpty: String? { isEmpty ? nil : self }
}
