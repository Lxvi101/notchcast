import AppKit
import os

/// MacTube's action surface and the owner of its queue: every yt-dlp process starts and ends here.
@MainActor
@Observable
final class MacTubeCoordinator {
    static let commands: Set<CommandID> = [.downloadVideo, .downloadAudio, .macTubeDownloads]

    let store: MacTubeStore
    let session = MacTubeSession()
    private(set) var tools = MacTubeTools()

    @ObservationIgnored private let settings: AppSettings
    @ObservationIgnored private let appIndex: AppIndex
    @ObservationIgnored private let palette: PaletteState
    @ObservationIgnored private let paletteCoordinator: PaletteCoordinator
    /// HUDs and dialogs are AppCore's to present; nothing else is read through it.
    @ObservationIgnored private unowned let core: AppCore
    @ObservationIgnored private let managedDirectory: URL
    @ObservationIgnored private var running: [UUID: MacTubeProcess] = [:]
    @ObservationIgnored private var lookupTask: Task<Void, Never>?
    @ObservationIgnored private var scanTask: Task<MacTubeTools, Never>?
    @ObservationIgnored private var updateTask: Task<Void, Never>?
    /// The chosen tool paths the last scan answered; a different choice needs a new scan.
    @ObservationIgnored private var scannedChoices: [String?]?
    private static let log = Logger(subsystem: "com.notchcast", category: "MacTube")
    /// Long enough to let a pasted link settle, short enough that reading it feels immediate.
    private static let lookupDebounce = Duration.milliseconds(250)
    /// yt-dlp prints a line per chunk; the rows only need to move a few times a second.
    private static let progressInterval = Duration.milliseconds(250)

    init(
        store: MacTubeStore, settings: AppSettings, appIndex: AppIndex, palette: PaletteState,
        paletteCoordinator: PaletteCoordinator, core: AppCore,
        managedDirectory: URL = MacTubeToolScanner.managedDirectory()
    ) {
        self.store = store
        self.settings = settings
        self.appIndex = appIndex
        self.palette = palette
        self.paletteCoordinator = paletteCoordinator
        self.core = core
        self.managedDirectory = managedDirectory
    }

    func applyEnabled() {
        appIndex.setCommandsVisible(Self.commands, settings.macTubeEnabled)
        guard !settings.macTubeEnabled else { return }
        lookupTask?.cancel()
        session.clear()
        if palette.mode.isMacTube { palette.prepare(mode: .launcher) }
    }

    // MARK: - Commands

    /// Opens on the copied link when there is one, so the common case is one ↵ away.
    func showDownload(_ kind: MacTubeMediaKind) {
        store.loadIfNeeded()
        session.kind = kind
        let copied = NSPasteboard.general.string(forType: .string).flatMap(MacTubeURLPolicy.link(in:))
        paletteCoordinator.togglePalette(mode: .macTube, seeding: copied?.absoluteString)
        prepareTools()
    }

    func showDownloads() {
        store.loadIfNeeded()
        paletteCoordinator.togglePalette(mode: .macTubeDownloads)
        prepareTools()
    }

    func showPlaylist() {
        guard session.link?.isPlaylist == true else { return }
        palette.push(mode: .macTubePlaylist)
    }

    func showSettings() {
        paletteCoordinator.hidePalette(restoreFocus: false)
        core.settingsCoordinator.showSettings(tab: .macTube)
    }

    // MARK: - Reading a link

    /// Debounced and off the main actor; a newer query stops the yt-dlp reading the older one.
    func lookUp(_ query: String, chromeSignIn: Bool = false, force: Bool = false) {
        guard let url = MacTubeURLPolicy.link(in: query) else {
            lookupTask?.cancel()
            if session.lookup != nil { session.clear() }
            return
        }
        let wantsChrome = chromeSignIn || settings.macTubeUsesChromeSignIn
        if !force, session.lookup?.url == url, session.usesChromeSignIn == wantsChrome { return }
        lookupTask?.cancel()
        session.begin(url, chromeSignIn: wantsChrome)
        lookupTask = Task { [weak self] in
            try? await Task.sleep(for: Self.lookupDebounce)
            guard !Task.isCancelled, let self else { return }
            let tools = await ensureTools()
            guard !Task.isCancelled else { return }
            guard let ytDlp = tools.ytDlpPath else { return }
            let result = await Self.readLink(
                url, ytDlp: ytDlp, chromeSignIn: wantsChrome,
                runtime: MacTubeToolPolicy.runtimeArgument(path: tools.jsRuntimePath))
            guard !Task.isCancelled else { return }
            session.finish(url, with: result)
        }
    }

    @concurrent private static func readLink(
        _ url: URL, ytDlp: String, chromeSignIn: Bool, runtime: String?
    ) async -> Result<MacTubeLink, MacTubeFailure> {
        let arguments = MacTubeArguments.metadata(url: url, usesChromeSignIn: chromeSignIn, jsRuntime: runtime)
        guard
            let result = await MacTubeProcess.run(
                executable: ytDlp, arguments: arguments, environment: MacTubeToolScanner.environment())
        else {
            return .failure(MacTubeFailure(kind: .other, message: String(localized: "yt-dlp couldn’t be started.")))
        }
        guard result.succeeded else {
            return .failure(MacTubeFailure.classify(result.errors, usedChromeSignIn: chromeSignIn))
        }
        do {
            return .success(try MacTubeLink.parse(Data(result.output.utf8), requested: url))
        } catch {
            return .failure(
                MacTubeFailure(
                    kind: .other, message: String(localized: "No downloadable videos were found at that link.")))
        }
    }

    // MARK: - Queueing

    /// `quality` and `audioFormat` default to the pane's choices; the palette closes behind it.
    func download(
        _ videos: [MacTubeVideo], as kind: MacTubeMediaKind, quality: MacTubeQuality? = nil,
        audioFormat: MacTubeAudioFormat? = nil
    ) {
        store.loadIfNeeded()
        paletteCoordinator.hidePalette(restoreFocus: true)
        let request = MacTubeRequest(
            kind: kind, quality: quality ?? settings.macTubeQuality,
            audioFormat: audioFormat ?? settings.macTubeAudioFormat,
            usesChromeSignIn: settings.macTubeUsesChromeSignIn || session.usesChromeSignIn)
        let (fresh, skipped) = MacTubeQueuePolicy.fresh(
            videos, kind: kind, jobs: store.jobs, history: store.history,
            fileExists: { FileManager.default.fileExists(atPath: $0) })
        guard let first = fresh.first else {
            let message =
                videos.count == 1
                ? String(localized: "“\(videos[0].title)” is already downloaded or queued.")
                : String(localized: "Those videos are already downloaded or queued.")
            core.showMessage(message, tone: .neutral)
            return
        }
        store.append(fresh.map { MacTubeJob(id: UUID(), video: $0, request: request) })
        if fresh.count == 1, skipped == 0 {
            core.showMessage(String(localized: "Downloading “\(first.title)”"), tone: .neutral)
        } else if skipped == 0 {
            core.showMessage(String(localized: "Downloading \(fresh.count) videos"), tone: .neutral)
        } else {
            core.showMessage(
                String(localized: "Downloading \(fresh.count) videos, skipping \(skipped) already saved"),
                tone: .neutral)
        }
        schedule()
    }

    /// Fills free slots in queue order; a job that cannot start fails at once and frees its slot.
    private func schedule() {
        guard tools.scannedAt != nil, updateTask == nil else {
            Task { [weak self] in
                await self?.ensureTools()
                self?.schedule()
            }
            return
        }
        var attempted = Set<UUID>()
        while let id = MacTubeQueuePolicy.jobsToStart(store.jobs, concurrency: settings.macTubeConcurrency)
            .first(where: { attempted.insert($0).inserted })
        {
            start(id)
        }
    }

    private func start(_ id: UUID) {
        guard let job = store.job(id: id), job.status == .queued, running[id] == nil else { return }
        guard let ytDlp = tools.ytDlpPath else {
            return fail(
                id, MacTubeFailure(kind: .other, message: String(localized: "yt-dlp isn’t installed.")))
        }
        if job.request.kind == .audio, job.request.audioFormat.needsConversion, !tools.hasFFmpeg {
            return fail(id, .needsFFmpeg(for: job.request.audioFormat))
        }
        let folder = outputFolder
        try? FileManager.default.createDirectory(
            at: URL(filePath: folder, directoryHint: .isDirectory), withIntermediateDirectories: true)
        let environment = MacTubeArguments.Environment(
            outputFolder: folder, embedsMetadata: settings.macTubeEmbedsMetadata,
            embedsThumbnail: settings.macTubeEmbedsThumbnail,
            removesSponsors: settings.macTubeRemovesSponsors, ffmpegPath: tools.ffmpegPath,
            jsRuntime: MacTubeToolPolicy.runtimeArgument(path: tools.jsRuntimePath))
        guard
            let process = MacTubeProcess.launch(
                executable: ytDlp,
                arguments: MacTubeArguments.download(job.video, request: job.request, environment: environment),
                environment: MacTubeToolScanner.environment())
        else {
            return fail(id, MacTubeFailure(kind: .other, message: String(localized: "yt-dlp couldn’t be started.")))
        }
        running[id] = process
        store.update(id) { $0.status = .downloading }
        Task { [weak self] in await self?.follow(process, jobID: id) }
    }

    private func follow(_ process: MacTubeProcess, jobID: UUID) async {
        var parser = MacTubeOutputParser()
        var errors: [String] = []
        var savedPath: String?
        var lastTick = ContinuousClock.now - Self.progressInterval
        for await event in process.events {
            switch event {
            case .output(let line):
                switch parser.consume(line) {
                case .downloading(let fraction, let speed, let eta):
                    let now = ContinuousClock.now
                    guard now - lastTick >= Self.progressInterval || fraction >= 1 else { continue }
                    lastTick = now
                    store.update(jobID, persist: false) { job in
                        guard job.status == .downloading else { return }
                        job.fraction = fraction
                        job.speed = speed
                        job.eta = eta
                    }
                case .processing:
                    store.update(jobID, persist: false) { job in
                        guard job.status == .downloading else { return }
                        job.status = .processing
                        job.speed = nil
                        job.eta = nil
                    }
                case .finished(let path):
                    savedPath = path
                case nil:
                    break
                }
            case .error(let line):
                errors.append(line)
                if errors.count > 30 { errors.removeFirst() }
            case .exited(let status):
                finish(jobID, status: status, savedPath: savedPath, errors: errors)
            }
        }
    }

    private func finish(_ id: UUID, status: Int32, savedPath: String?, errors: [String]) {
        running[id] = nil
        defer { schedule() }
        guard let job = store.job(id: id), job.status != .cancelled else { return }
        guard status == 0 else {
            let failure = MacTubeFailure.classify(
                errors.joined(separator: "\n"), usedChromeSignIn: job.request.usesChromeSignIn)
            return fail(id, failure)
        }
        let item = MacTubeHistoryItem(
            id: UUID(), video: job.video, request: job.request, outputPath: savedPath ?? outputFolder,
            completedAt: .now)
        store.complete(id, item: item)
        core.showMessage(String(localized: "Downloaded “\(job.video.title)”"), tone: .success)
    }

    private func fail(_ id: UUID, _ failure: MacTubeFailure) {
        store.update(id) { job in
            job.status = .failed
            job.failure = failure
            job.speed = nil
            job.eta = nil
        }
        let title = store.job(id: id)?.video.title ?? ""
        core.showMessage(String(localized: "\(failure.title): \(title)"), tone: .danger)
    }

    // MARK: - Job actions

    func pause(_ id: UUID) {
        guard let process = running[id], let job = store.job(id: id),
            job.status == .downloading || job.status == .processing
        else { return }
        process.pause()
        store.update(id) { job in
            job.status = .paused
            job.speed = nil
            job.eta = nil
        }
        schedule()
    }

    func resume(_ id: UUID) {
        guard let process = running[id], store.job(id: id)?.status == .paused else { return }
        process.resume()
        store.update(id) { $0.status = .downloading }
    }

    func cancel(_ id: UUID) {
        guard store.job(id: id)?.isActive == true else { return }
        store.update(id) { job in
            job.status = .cancelled
            job.speed = nil
            job.eta = nil
        }
        running[id]?.stop()
        schedule()
    }

    func retry(_ id: UUID, withChromeSignIn: Bool = false) {
        guard store.job(id: id)?.canRetry == true else { return }
        store.update(id) { $0 = MacTubeQueuePolicy.retried($0, forcingChromeSignIn: withChromeSignIn) }
        schedule()
    }

    func remove(_ id: UUID) {
        cancel(id)
        store.removeJobs { $0.id == id }
    }

    func clearFinished() {
        store.removeJobs { !$0.isActive }
    }

    func removeHistory(_ id: UUID) {
        store.removeHistory { $0.id == id }
    }

    func clearHistory() {
        Task {
            guard
                await core.confirm(
                    title: String(localized: "Clear MacTube history?"),
                    message: String(localized: "The downloaded files stay where they are."),
                    symbol: CommandID.macTubeDownloads.sfSymbol, confirmTitle: String(localized: "Clear History"))
            else { return }
            store.removeHistory { _ in true }
        }
    }

    func reveal(_ path: String) {
        guard FileManager.default.fileExists(atPath: path) else {
            return core.showMessage(String(localized: "That file has been moved or deleted."), tone: .danger)
        }
        paletteCoordinator.hidePalette(restoreFocus: false)
        AppLauncher.showInFinder(URL(filePath: path))
    }

    func open(_ path: String) {
        guard FileManager.default.fileExists(atPath: path) else {
            return core.showMessage(String(localized: "That file has been moved or deleted."), tone: .danger)
        }
        paletteCoordinator.hidePalette(restoreFocus: false)
        AppLauncher.open(URL(filePath: path))
    }

    func openPage(_ video: MacTubeVideo) {
        guard let url = URL(string: video.pageURL) else { return }
        paletteCoordinator.hidePalette(restoreFocus: false)
        AppLauncher.open(url)
    }

    func copyLink(_ video: MacTubeVideo) {
        paletteCoordinator.hidePalette(restoreFocus: true)
        _ = Paster.copyPlainText(video.pageURL)
        core.showMessage(String(localized: "Copied link"), tone: .success)
    }

    // MARK: - Settings

    var outputFolder: String { MacTubeFolders.outputFolder(chosen: settings.macTubeOutputFolder) }

    /// A new chosen path is scanned at once once anything has looked, so the pane shows it found.
    func applyToolChoices() {
        guard tools.scannedAt != nil else { return }
        Task { await rescanTools() }
    }

    /// Settings asks; the main app runs the tool work, so both processes agree on what exists.
    func perform(_ request: MacTubeSettingsRequest) {
        switch request {
        case .refreshTools: Task { await rescanTools() }
        case .installYtDlp: Task { await installYtDlp(announcing: false) }
        case .updateYtDlp: Task { await updateYtDlp(automatic: false) }
        }
    }

    // MARK: - Tools

    /// Scans once per set of chosen paths, waiting out an update so no run starts a half-written file.
    @discardableResult
    func ensureTools() async -> MacTubeTools {
        if let updateTask { await updateTask.value }
        let choices = [settings.macTubeYtDlpPath, settings.macTubeFFmpegPath]
        if tools.scannedAt != nil, scannedChoices == choices, scanTask == nil { return tools }
        return await rescanTools()
    }

    @discardableResult
    func rescanTools() async -> MacTubeTools {
        if let scanTask { return await scanTask.value }
        let choices = [settings.macTubeYtDlpPath, settings.macTubeFFmpegPath]
        if tools.activity == .idle { tools.activity = .scanning }
        let directory = managedDirectory
        let task = Task.detached(priority: .userInitiated) {
            await MacTubeToolScanner.scan(
                customYtDlp: choices[0], customFFmpeg: choices[1], managedDirectory: directory)
        }
        scanTask = task
        var scanned = await task.value
        scanTask = nil
        scannedChoices = choices
        scanned.activity = tools.activity == .scanning ? .idle : tools.activity
        tools = scanned
        return scanned
    }

    /// The first open of a day updates the copy Notchcast manages, before anything runs it.
    private func prepareTools() {
        Task { [weak self] in
            guard let self else { return }
            let tools = await ensureTools()
            guard tools.ytDlpIsManaged, running.isEmpty,
                MacTubeToolPolicy.isUpdateDue(lastCheck: store.lastToolUpdateCheck, now: .now)
            else { return }
            await updateYtDlp(automatic: true)
        }
    }

    func installYtDlp(announcing: Bool = true) async {
        guard tools.activity == .idle || tools.activity == .scanning else { return }
        tools.activity = .installing
        tools.problem = nil
        if announcing { core.showProgress(String(localized: "Installing yt-dlp…")) }
        do {
            let version = try await MacTubeToolInstaller.install(into: managedDirectory)
            store.noteToolUpdateCheck(.now)
            tools.activity = .idle
            await rescanTools()
            core.showMessage(String(localized: "yt-dlp \(version) is installed"), tone: .success)
            if palette.mode == .macTube { lookUp(palette.query, force: true) }
        } catch {
            tools.activity = .idle
            tools.problem = error.localizedDescription
            if announcing { core.hideProgress() }
            core.showMessage(String(localized: "yt-dlp couldn’t be installed"), tone: .danger)
        }
    }

    private func updateYtDlp(automatic: Bool) async {
        guard tools.activity == .idle, tools.ytDlpIsManaged, let executable = tools.ytDlpPath else { return }
        tools.activity = .updating
        tools.problem = nil
        let task = Task { [weak self] in
            do {
                try await MacTubeToolInstaller.update(executable: executable)
                self?.store.noteToolUpdateCheck(.now)
            } catch {
                Self.log.error("yt-dlp update failed: \(error.localizedDescription, privacy: .public)")
                if !automatic { self?.tools.problem = error.localizedDescription }
            }
        }
        updateTask = task
        await task.value
        updateTask = nil
        tools.activity = .idle
        await rescanTools()
        if !automatic, tools.problem == nil {
            core.showMessage(String(localized: "yt-dlp is up to date"), tone: .success)
        }
    }

    // MARK: - Termination

    /// Each job's process group is stopped; the saved queue brings them back as interrupted.
    func prepareForTermination() {
        running.values.forEach { $0.stop() }
        store.saveNow()
    }
}

extension PaletteMode {
    var isMacTube: Bool { self == .macTube || self == .macTubePlaylist || self == .macTubeDownloads }
}
