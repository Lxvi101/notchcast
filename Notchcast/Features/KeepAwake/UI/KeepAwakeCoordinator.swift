import AppKit

/// Keep Awake's action surface: the commands, the session behind the power assertions, the cup.
@MainActor
@Observable
final class KeepAwakeCoordinator {
    /// What holds the Mac awake right now; nil holds nothing and arms nothing.
    private(set) var active: KeepAwakeSession?
    /// The regular apps running when Caffeinate While opened, so typing never re-reads them.
    private(set) var runningApps: [KeepAwakeRunningApp] = []
    let schedules = KeepAwakeScheduleStore()

    /// The user's own session; a schedule's window is derived, never stored.
    @ObservationIgnored private var manual: KeepAwakeSession?
    @ObservationIgnored private var assertions: [PowerAssertion] = []
    /// What `assertions` were taken for, so an unchanged resolution keeps them rather than re-taking.
    @ObservationIgnored private var held: Held?
    @ObservationIgnored private var wakeTask: Task<Void, Never>?
    @ObservationIgnored private var screenSaverTask: Task<Void, Never>?
    @ObservationIgnored private var appObservation: (processID: Int32, token: NotificationToken)?
    @ObservationIgnored private var clockObservations: [NotificationToken] = []
    @ObservationIgnored private var menuBar: KeepAwakeMenuBarController?
    private let settings: AppSettings
    private let paletteCoordinator: PaletteCoordinator
    /// HUD and Settings presentation only — never for state this type owns.
    private unowned let core: AppCore

    private struct Held: Equatable {
        let session: KeepAwakeSession
        let options: KeepAwakeOptions
    }

    private static let assertionName = "Notchcast Keep Awake"

    init(settings: AppSettings, paletteCoordinator: PaletteCoordinator, core: AppCore) {
        self.settings = settings
        self.paletteCoordinator = paletteCoordinator
        self.core = core
    }

    isolated deinit {
        wakeTask?.cancel()
        screenSaverTask?.cancel()
        menuBar?.remove()
    }

    /// Launch: a schedule in force resumes, and the launch preference starts an open-ended session.
    func start() {
        if settings.keepAwakeStartsOnLaunch,
            KeepAwakePolicy.window(
                schedules: schedules.schedules, at: Date(), calendar: .current) == nil
        {
            manual = .indefinite(now: Date())
        }
        reconcile()
    }

    // MARK: - Commands

    /// The one funnel every route takes: a launcher row, its shortcut, a link or the menu bar.
    func run(_ command: CommandID, argument: String? = nil) {
        let typed = argument?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        switch command {
        case .caffeinate: caffeinate()
        case .decaffeinate: decaffeinate()
        case .toggleCaffeinate: active == nil ? caffeinate() : decaffeinate()
        case .caffeinateFor: typed.isEmpty ? show(.caffeinateFor) : caffeinate(for: typed)
        case .caffeinateUntil: typed.isEmpty ? show(.caffeinateUntil) : caffeinate(until: typed)
        case .caffeinateWhile: showRunningApps()
        case .scheduleCaffeination: show(.caffeinationSchedules)
        case .caffeinateStatus: report(KeepAwakeText.status(of: active, now: Date()), tone: .neutral)
        default: break
        }
    }

    func caffeinate() {
        begin(.indefinite(now: Date()), message: String(localized: "Your Mac is now caffeinated"))
    }

    func caffeinate(for duration: KeepAwakeDuration) {
        let text = KeepAwakeText.duration(duration.seconds)
        begin(
            .lasting(duration, now: Date()), message: String(localized: "Caffeinating your Mac for \(text)"))
    }

    func caffeinate(until end: Date) {
        let now = Date()
        guard let session = KeepAwakeSession.until(end, now: now) else {
            return report(String(localized: "That time has already passed"), tone: .danger)
        }
        let moment = KeepAwakeText.moment(end, now: now)
        begin(session, message: String(localized: "Caffeinating your Mac until \(moment)"))
    }

    func caffeinate(whileRunning app: KeepAwakeRunningApp) {
        guard let running = NSRunningApplication(processIdentifier: app.processID), !running.isTerminated
        else {
            return report(String(localized: "\(app.name) is no longer running"), tone: .danger)
        }
        begin(
            .whileRunning(name: app.name, processID: app.processID, now: Date()),
            message: String(localized: "Caffeinating your Mac while \(app.name) is running"))
    }

    func decaffeinate() {
        dismissPalette()
        guard active != nil else {
            return report(String(localized: "Your Mac isn't caffeinated"), tone: .neutral)
        }
        let now = Date()
        switch KeepAwakePolicy.stopDecision(
            schedules: schedules.schedules, now: now, calendar: .current,
            pausesSchedules: settings.keepAwakeStopPausesSchedules)
        {
        case .stop:
            manual = nil
            reconcile()
            report(String(localized: "Your Mac is no longer caffeinated"), tone: .success)
        case .pauseAndStop(let weekday):
            manual = nil
            schedules.setPaused(true, weekday: weekday)
            reconcile()
            report(
                String(localized: "Your Mac is no longer caffeinated, and today's schedule is paused"),
                tone: .success)
        case .refuse(let until):
            let moment = KeepAwakeText.moment(until, now: now)
            report(
                String(
                    localized: """
                        A schedule keeps your Mac awake until \(moment). \
                        Pause it in Schedule Caffeination to decaffeinate.
                        """),
                tone: .danger)
        }
    }

    private func caffeinate(for text: String) {
        guard let duration = KeepAwakeDuration(parsing: text) else {
            return report(String(localized: "“\(text)” isn't a duration. Try 1h 30m."), tone: .danger)
        }
        caffeinate(for: duration)
    }

    private func caffeinate(until text: String) {
        guard let end = KeepAwakeTimeOfDay.nextOccurrence(of: text, after: Date(), calendar: .current) else {
            return report(String(localized: "“\(text)” isn't a time. Try 5pm or 17:30."), tone: .danger)
        }
        caffeinate(until: end)
    }

    private func begin(_ session: KeepAwakeSession, message: String) {
        dismissPalette()
        manual = session
        reconcile()
        guard active == session, !assertions.isEmpty else {
            manual = nil
            reconcile()
            return report(String(localized: "Couldn't keep your Mac awake"), tone: .danger)
        }
        report(message, tone: .success)
    }

    // MARK: - Screens

    func show(_ mode: PaletteMode) {
        paletteCoordinator.showPalette(mode: mode)
    }

    private func showRunningApps() {
        let own = ProcessInfo.processInfo.processIdentifier
        runningApps = NSWorkspace.shared.runningApplications
            .filter { $0.activationPolicy == .regular && $0.processIdentifier != own && !$0.isTerminated }
            .compactMap(KeepAwakeRunningApp.init)
            .sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
        show(.caffeinateWhile)
    }

    func showSettings() {
        dismissPalette()
        core.settingsCoordinator.showSettings(tab: .keepAwake)
    }

    // MARK: - Schedules

    func saveSchedule(_ request: KeepAwakeScheduleRequest) {
        schedules.set(request.schedules)
        reconcile()
        core.palette.query = ""
        report(String(localized: "Schedule saved"), tone: .success)
    }

    func setSchedulePaused(_ paused: Bool, weekday: Int) {
        schedules.setPaused(paused, weekday: weekday)
        reconcile()
    }

    func deleteSchedule(weekday: Int) {
        schedules.remove(weekday: weekday)
        reconcile()
    }

    /// Whether `schedule` is the window holding the Mac awake this minute.
    func isRunning(_ schedule: KeepAwakeSchedule) -> Bool {
        active?.reason == .schedule(weekday: schedule.weekday)
    }

    // MARK: - Settings

    /// A changed box takes effect on the session already running, not only on the next one.
    func applyOptions() {
        hold(active)
        applyScreenSaver()
    }

    func applyMenuBar() {
        let isActive = active != nil
        guard settings.keepAwakeMenuBar.shows(isActive: isActive) else {
            menuBar?.remove()
            menuBar = nil
            return
        }
        if menuBar == nil { menuBar = KeepAwakeMenuBarController(coordinator: self) }
        menuBar?.update(icon: settings.keepAwakeMenuBarIcon, isActive: isActive)
    }

    // MARK: - The session

    private func reconcile() {
        let resolution = KeepAwakePolicy.resolve(
            manual: manual, schedules: schedules.schedules, now: Date(), calendar: .current)
        manual = resolution.manual
        if active != resolution.active { active = resolution.active }
        hold(resolution.active)
        watchApp(of: resolution.manual)
        arm(resolution.wake)
        watchClock(resolution.active != nil || resolution.wake != nil)
        applyScreenSaver()
        applyMenuBar()
    }

    private func hold(_ session: KeepAwakeSession?) {
        guard let session else {
            assertions = []
            held = nil
            return
        }
        let wanted = Held(session: session, options: settings.keepAwakeOptions)
        guard wanted != held else { return }
        let timeout = session.ends.map { $0.timeIntervalSinceNow }
        // Taken before the old ones drop, so a change of options never leaves a gap.
        assertions = wanted.options.assertions.compactMap {
            PowerAssertion($0, name: Self.assertionName, timeout: timeout)
        }
        held = assertions.isEmpty ? nil : wanted
    }

    /// One sleep to the next moment anything can change; nothing is armed when nothing can.
    private func arm(_ wake: Date?) {
        wakeTask?.cancel()
        wakeTask = nil
        guard let wake else { return }
        let delay = max(wake.timeIntervalSinceNow, 0)
        wakeTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(delay), tolerance: .seconds(1))
            guard !Task.isCancelled else { return }
            self?.reconcile()
        }
    }

    private func watchApp(of session: KeepAwakeSession?) {
        guard case .app(_, let processID)? = session?.reason else {
            appObservation = nil
            return
        }
        guard appObservation?.processID != processID else { return }
        let center = NSWorkspace.shared.notificationCenter
        let token = center.addObserver(
            forName: NSWorkspace.didTerminateApplicationNotification, object: nil, queue: .main
        ) { [weak self] note in
            let app = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication
            guard app?.processIdentifier == processID else { return }
            Task { @MainActor in self?.appTerminated(processID) }
        }
        appObservation = (processID, NotificationToken(token, center: center))
        // It may have quit between being picked and being watched, and no notification would follow.
        if NSRunningApplication(processIdentifier: processID)?.isTerminated ?? true {
            Task { @MainActor [weak self] in self?.appTerminated(processID) }
        }
    }

    private func appTerminated(_ processID: Int32) {
        guard case .app(_, processID)? = manual?.reason else { return }
        manual = nil
        reconcile()
    }

    /// A Mac woken from sleep, or a clock or zone moved, invalidates the one armed sleep.
    private func watchClock(_ needed: Bool) {
        guard needed else {
            clockObservations = []
            return
        }
        guard clockObservations.isEmpty else { return }
        let workspace = NSWorkspace.shared.notificationCenter
        let local = NotificationCenter.default
        clockObservations = [
            observe(workspace, NSWorkspace.didWakeNotification),
            observe(local, .NSSystemClockDidChange),
            observe(local, .NSSystemTimeZoneDidChange)
        ]
    }

    private func observe(_ center: NotificationCenter, _ name: Notification.Name) -> NotificationToken {
        let token = center.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
            Task { @MainActor in self?.retake() }
        }
        return NotificationToken(token, center: center)
    }

    /// The kernel's timeouts count elapsed time, so after a clock jump they are re-taken from `ends`.
    private func retake() {
        held = nil
        reconcile()
    }

    private func applyScreenSaver() {
        guard active != nil, settings.keepAwakeOptions.watchesScreenSaver else {
            screenSaverTask?.cancel()
            screenSaverTask = nil
            return
        }
        guard screenSaverTask == nil else { return }
        screenSaverTask = Task {
            while !Task.isCancelled {
                let step = KeepAwakeScreenSaverPolicy.step(
                    idle: ScreenSaverLauncher.idleSeconds(), delay: ScreenSaverLauncher.delay(),
                    isLocked: ScreenSaverLauncher.isLocked, isRunning: ScreenSaverLauncher.isRunning)
                let wait: TimeInterval
                switch step {
                case .off: return
                case .launch:
                    ScreenSaverLauncher.launch()
                    wait = TimeInterval(ScreenSaverLauncher.delay())
                case .wait(let seconds): wait = seconds
                }
                try? await Task.sleep(for: .seconds(max(wait, KeepAwakeScreenSaverPolicy.minimumWait)))
            }
        }
    }

    // MARK: - Feedback

    private func dismissPalette() {
        guard paletteCoordinator.isVisible else { return }
        paletteCoordinator.hidePalette()
    }

    private func report(_ message: String, tone: DialogTone) {
        dismissPalette()
        core.showMessage(message, tone: tone)
    }
}

/// A regular app as Caffeinate While lists it: enough to show it and to know when it quits.
struct KeepAwakeRunningApp: Equatable, Identifiable {
    let name: String
    let processID: Int32
    let bundleURL: URL?
    let bundleID: String?

    var id: Int32 { processID }

    init?(_ app: NSRunningApplication) {
        guard let name = app.localizedName else { return nil }
        self.name = name
        processID = app.processIdentifier
        bundleURL = app.bundleURL
        bundleID = app.bundleIdentifier
    }
}

extension CommandID {
    /// The two whose typed value is their input, read from the row's inline field.
    var takesKeepAwakeArgument: Bool { self == .caffeinateFor || self == .caffeinateUntil }
}
