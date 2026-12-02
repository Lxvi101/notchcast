import Foundation
import os

/// The download queue and history, kept in one small file read on first use rather than at launch.
@MainActor
@Observable
final class MacTubeStore {
    private(set) var jobs: [MacTubeJob] = []
    private(set) var history: [MacTubeHistoryItem] = []
    private(set) var lastToolUpdateCheck: Date?
    @ObservationIgnored private(set) var isLoaded = false
    @ObservationIgnored private var saveTask: Task<Void, Never>?
    @ObservationIgnored private let fileURL: URL
    private nonisolated static let log = Logger(subsystem: "com.notchcast", category: "MacTube")
    /// Status changes arrive in bursts as a playlist starts, so they settle into one write.
    private static let saveDelay = Duration.milliseconds(500)

    init(fileURL: URL = AppPaths.applicationSupport().appending(path: "MacTube/library.json")) {
        self.fileURL = fileURL
    }

    /// Unfinished jobs come back interrupted: whatever ran them ended with the last process.
    func loadIfNeeded() {
        guard !isLoaded else { return }
        isLoaded = true
        let library = MacTubeLibrary.decode(try? Data(contentsOf: fileURL))
        jobs = MacTubeQueuePolicy.recovered(library.jobs)
        history = library.history
        lastToolUpdateCheck = library.lastToolUpdateCheck
    }

    func job(id: UUID) -> MacTubeJob? {
        jobs.first { $0.id == id }
    }

    func append(_ newJobs: [MacTubeJob]) {
        jobs += newJobs
        scheduleSave()
    }

    /// `persist` is false for progress ticks, which are worth showing but not worth a write.
    func update(_ id: UUID, persist: Bool = true, _ change: (inout MacTubeJob) -> Void) {
        guard let index = jobs.firstIndex(where: { $0.id == id }) else { return }
        var job = jobs[index]
        change(&job)
        guard job != jobs[index] else { return }
        jobs[index] = job
        if persist { scheduleSave() }
    }

    func removeJobs(where shouldRemove: (MacTubeJob) -> Bool) {
        let kept = jobs.filter { !shouldRemove($0) }
        guard kept.count != jobs.count else { return }
        jobs = kept
        scheduleSave()
    }

    /// A finished job leaves the queue and becomes a history row in the same change.
    func complete(_ id: UUID, item: MacTubeHistoryItem) {
        jobs.removeAll { $0.id == id }
        history = MacTubeQueuePolicy.recording(item, in: history)
        scheduleSave()
    }

    func removeHistory(where shouldRemove: (MacTubeHistoryItem) -> Bool) {
        let kept = history.filter { !shouldRemove($0) }
        guard kept.count != history.count else { return }
        history = kept
        scheduleSave()
    }

    func noteToolUpdateCheck(_ date: Date) {
        lastToolUpdateCheck = date
        scheduleSave()
    }

    /// Quitting cannot wait for the debounce, so the last state is written before the process ends.
    func saveNow() {
        guard isLoaded else { return }
        saveTask?.cancel()
        saveTask = nil
        Self.write(snapshot, to: fileURL)
    }

    private var snapshot: MacTubeLibrary {
        MacTubeLibrary(jobs: jobs, history: history, lastToolUpdateCheck: lastToolUpdateCheck)
    }

    private func scheduleSave() {
        saveTask?.cancel()
        saveTask = Task { [weak self] in
            try? await Task.sleep(for: Self.saveDelay)
            guard !Task.isCancelled, let self else { return }
            let library = snapshot
            let url = fileURL
            await Task.detached(priority: .utility) { Self.write(library, to: url) }.value
        }
    }

    private nonisolated static func write(_ library: MacTubeLibrary, to url: URL) {
        do {
            try FileManager.default.createDirectory(
                at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            try library.encoded().write(to: url, options: .atomic)
        } catch {
            log.error("Couldn't save the MacTube library: \(error.localizedDescription, privacy: .public)")
        }
    }
}
