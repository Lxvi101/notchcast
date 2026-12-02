import Foundation

/// The queue's decisions: what starts next, what is a duplicate, and how a retry changes a job.
enum MacTubeQueuePolicy {
    static let concurrencyRange = 1...4
    static let historyLimit = 500

    /// A paused download keeps its process but not its slot, so the rest of the queue moves on.
    static func jobsToStart(_ jobs: [MacTubeJob], concurrency: Int) -> [UUID] {
        let limit = min(max(concurrency, concurrencyRange.lowerBound), concurrencyRange.upperBound)
        let busy = jobs.count { $0.status == .downloading || $0.status == .processing }
        guard busy < limit else { return [] }
        return jobs.filter { $0.status == .queued }.prefix(limit - busy).map(\.id)
    }

    /// Skips what is already on its way, or already saved and still on disk, in the same kind.
    static func fresh(
        _ videos: [MacTubeVideo], kind: MacTubeMediaKind, jobs: [MacTubeJob],
        history: [MacTubeHistoryItem], fileExists: (String) -> Bool
    ) -> (fresh: [MacTubeVideo], skipped: Int) {
        var known = Set(jobs.filter { $0.isActive && $0.request.kind == kind }.map(\.video.id))
        for item in history where item.request.kind == kind && fileExists(item.outputPath) {
            known.insert(item.video.id)
        }
        var fresh: [MacTubeVideo] = []
        for video in videos where !known.contains(video.id) {
            known.insert(video.id)
            fresh.append(video)
        }
        return (fresh, videos.count - fresh.count)
    }

    /// A retry takes the failure's own advice: sign in through Chrome, or relax the format.
    static func retried(_ job: MacTubeJob, forcingChromeSignIn: Bool = false) -> MacTubeJob {
        var retried = job
        retried.status = .queued
        retried.fraction = 0
        retried.speed = nil
        retried.eta = nil
        retried.failure = nil
        retried.outputPath = nil
        switch job.failure?.kind {
        case .signInRequired: retried.request.usesChromeSignIn = true
        case .noCompatibleFormat:
            retried.request.quality = .best
            retried.request.audioFormat = .original
        default: break
        }
        if forcingChromeSignIn { retried.request.usesChromeSignIn = true }
        return retried
    }

    /// Newest first, one row per file, so downloading a file again moves it rather than doubling it.
    static func recording(
        _ item: MacTubeHistoryItem, in history: [MacTubeHistoryItem]
    ) -> [MacTubeHistoryItem] {
        let kept = history.filter { $0.outputPath != item.outputPath }
        return Array(([item] + kept).prefix(historyLimit))
    }

    /// What survives a relaunch: unfinished jobs come back stopped, each with a Retry.
    static func recovered(_ jobs: [MacTubeJob]) -> [MacTubeJob] {
        jobs.compactMap { job in
            switch job.status {
            case .completed: return nil
            case .failed, .cancelled: return job
            case .queued, .downloading, .paused, .processing:
                var stopped = job
                stopped.status = .failed
                stopped.failure = .interrupted
                stopped.speed = nil
                stopped.eta = nil
                return stopped
            }
        }
    }
}
