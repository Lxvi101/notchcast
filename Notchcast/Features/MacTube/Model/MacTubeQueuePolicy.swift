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

    /// Everything asked for downloads, saved before or not. Only an item already queued or running in
    /// the same kind and the same place is left out, because both would write the same file at once.
    static func fresh(
        _ videos: [MacTubeVideo], kind: MacTubeMediaKind, jobs: [MacTubeJob]
    ) -> (fresh: [MacTubeVideo], alreadyQueued: Int) {
        var busy = Set(jobs.filter { $0.isActive && $0.request.kind == kind }.map { Target($0.video) })
        var fresh: [MacTubeVideo] = []
        for video in videos where busy.insert(Target(video)).inserted {
            fresh.append(video)
        }
        return (fresh, videos.count - fresh.count)
    }

    /// What decides the file name: the same video at another playlist position is another file.
    private struct Target: Hashable {
        let id: String
        let playlistTitle: String?
        let playlistIndex: Int?

        init(_ video: MacTubeVideo) {
            id = video.id
            playlistTitle = video.playlistTitle
            playlistIndex = video.playlistIndex
        }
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
        retried.resumesPartialFile = true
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

    /// Newest first, one row per file, so a file downloaded again moves rather than doubles.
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
