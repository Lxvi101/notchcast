import SwiftUI

/// MacTube Downloads: the queue with its progress, then the history, both filtered by the field.
struct MacTubeDownloadsScreen: PaletteScreen {
    enum Row: Identifiable, Equatable {
        case job(MacTubeJob)
        case saved(MacTubeHistoryItem)

        var id: String {
            switch self {
            case .job(let job): "job-" + job.id.uuidString
            case .saved(let item): "saved-" + item.id.uuidString
            }
        }

        var video: MacTubeVideo {
            switch self {
            case .job(let job): job.video
            case .saved(let item): item.video
            }
        }
    }

    let core: AppCore
    let vm: PaletteState

    private var coordinator: MacTubeCoordinator { core.macTubeCoordinator }
    private var store: MacTubeStore { coordinator.store }
    private var metrics: InterfaceMetrics { core.settings.interfaceSize.metrics }

    var rows: [Row] {
        let query = vm.query.trimmingCharacters(in: .whitespacesAndNewlines)
        let matches = { (video: MacTubeVideo) in
            query.isEmpty || video.title.localizedStandardContains(query)
                || video.uploader.localizedStandardContains(query)
        }
        return store.jobs.filter { matches($0.video) }.map(Row.job)
            + store.history.filter { matches($0.video) }.map(Row.saved)
    }

    private func row(at selection: Int) -> Row? {
        let rows = rows
        return rows.indices.contains(selection) ? rows[selection] : nil
    }

    var primaryActionTitle: String {
        switch row(at: vm.selection) {
        case .job(let job):
            switch job.status {
            case .downloading, .processing: String(localized: "Pause")
            case .paused: String(localized: "Resume")
            case .failed where !job.canRetry: String(localized: "Remove")
            case .failed, .cancelled: String(localized: "Retry")
            case .queued, .completed: String(localized: "Cancel Download")
            }
        case .saved: String(localized: "Open File")
        case nil: String(localized: "Open File")
        }
    }

    func activate(at selection: Int) {
        switch row(at: selection) {
        case .job(let job):
            switch job.status {
            case .downloading, .processing: coordinator.pause(job.id)
            case .paused: coordinator.resume(job.id)
            case .failed, .cancelled:
                if job.canRetry { coordinator.retry(job.id) } else { coordinator.remove(job.id) }
            case .queued, .completed: coordinator.cancel(job.id)
            }
        case .saved(let item): coordinator.open(item.outputPath)
        case nil: break
        }
    }

    /// ⌘↵ is the row's way out: reveal what was saved, stop what is running, drop what failed.
    func secondary(at selection: Int) -> Bool {
        switch row(at: selection) {
        case .job(let job) where job.isActive: coordinator.cancel(job.id)
        case .job(let job): coordinator.remove(job.id)
        case .saved(let item): coordinator.reveal(item.outputPath)
        case nil: return false
        }
        return true
    }

    func perform(_ shortcut: PaletteShortcut, at selection: Int) -> Bool {
        let row = row(at: selection)
        switch shortcut {
        case .settings: coordinator.showSettings()
        case .deleteAll: coordinator.clearHistory()
        case .delete:
            switch row {
            case .job(let job): coordinator.remove(job.id)
            case .saved(let item): coordinator.removeHistory(item.id)
            case nil: return false
            }
        case .showInFinder:
            guard case .saved(let item) = row else { return false }
            coordinator.reveal(item.outputPath)
        case .copyPath:
            guard let video = row?.video else { return false }
            coordinator.copyLink(video)
        case .openInApp:
            guard let video = row?.video else { return false }
            coordinator.openPage(video)
        default:
            return false
        }
        return true
    }

    func actions(at selection: Int) -> PopoverMenuContent? {
        guard let row = row(at: selection) else { return nil }
        var items: [PopoverMenuItem]
        switch row {
        case .job(let job): items = jobActions(job)
        case .saved(let item): items = savedActions(item)
        }
        items += [
            PopoverMenuItem(
                title: String(localized: "Copy Link"), systemImage: "link", startsSection: true, shortcut: "⌃⌘C"
            ) { coordinator.copyLink(row.video) },
            PopoverMenuItem(title: String(localized: "Open in Browser"), systemImage: "safari", shortcut: "⌘O") {
                coordinator.openPage(row.video)
            },
            PopoverMenuItem(
                title: String(localized: "Clear Finished Downloads"), systemImage: "checkmark.circle",
                isEnabled: store.jobs.contains { !$0.isActive }, startsSection: true
            ) { coordinator.clearFinished() },
            PopoverMenuItem(
                title: String(localized: "Clear History…"), systemImage: "trash", isEnabled: !store.history.isEmpty,
                shortcut: "⌃⇧X", isDestructive: true
            ) { coordinator.clearHistory() }
        ]
        return PopoverMenuContent(header: row.video.title, items: items)
    }

    private func jobActions(_ job: MacTubeJob) -> [PopoverMenuItem] {
        var items: [PopoverMenuItem] = []
        switch job.status {
        case .downloading, .processing:
            items.append(PopoverMenuItem(title: String(localized: "Pause"), systemImage: "pause", shortcut: "↵") {
                coordinator.pause(job.id)
            })
        case .paused:
            items.append(PopoverMenuItem(title: String(localized: "Resume"), systemImage: "play", shortcut: "↵") {
                coordinator.resume(job.id)
            })
        case .failed, .cancelled:
            if job.canRetry {
                items.append(
                    PopoverMenuItem(title: String(localized: "Retry"), systemImage: "arrow.clockwise", shortcut: "↵") {
                        coordinator.retry(job.id)
                    })
            }
            if job.canRetry, !job.request.usesChromeSignIn {
                items.append(
                    PopoverMenuItem(title: String(localized: "Retry with Chrome Sign-In"), systemImage: "person.badge.key") {
                        coordinator.retry(job.id, withChromeSignIn: true)
                    })
            }
        case .queued, .completed:
            break
        }
        if job.isActive {
            items.append(
                PopoverMenuItem(
                    title: String(localized: "Cancel Download"), systemImage: "xmark.circle",
                    shortcut: job.status == .queued ? "↵" : "⌘↵", isDestructive: true
                ) { coordinator.cancel(job.id) })
        } else {
            items.append(
                PopoverMenuItem(
                    title: String(localized: "Remove from Queue"), systemImage: "trash", shortcut: "⌃X",
                    isDestructive: true
                ) { coordinator.remove(job.id) })
        }
        return items
    }

    private func savedActions(_ item: MacTubeHistoryItem) -> [PopoverMenuItem] {
        [
            PopoverMenuItem(title: String(localized: "Open File"), systemImage: "doc", shortcut: "↵") {
                coordinator.open(item.outputPath)
            },
            PopoverMenuItem(title: String(localized: "Show in Finder"), systemImage: "folder", shortcut: "⌘↵") {
                coordinator.reveal(item.outputPath)
            },
            PopoverMenuItem(
                title: String(localized: "Remove from History"), systemImage: "trash", shortcut: "⌃X",
                isDestructive: true
            ) { coordinator.removeHistory(item.id) }
        ]
    }

    func body(selection: Int, scroll: ScrollIntent) -> AnyView {
        let rows = rows
        guard !rows.isEmpty else {
            let filtering = !vm.query.trimmingCharacters(in: .whitespaces).isEmpty
            return AnyView(
                EmptyResults(
                    text: filtering ? String(localized: "No downloads match") : String(localized: "No downloads yet"),
                    detail: filtering
                        ? nil : String(localized: "Run Download Video or Download Audio with a link to start one."),
                    systemImage: CommandID.macTubeDownloads.sfSymbol))
        }
        let selectedID = rows.indices.contains(selection) ? rows[selection].id : nil
        var items: [Item] = []
        var hasQueueHeader = false
        var hasHistoryHeader = false
        for row in rows {
            switch row {
            case .job where !hasQueueHeader:
                items.append(.header(String(localized: "Queue"), isFirst: true))
                hasQueueHeader = true
            case .saved where !hasHistoryHeader:
                items.append(.header(String(localized: "History"), isFirst: items.isEmpty))
                hasHistoryHeader = true
            default:
                break
            }
            items.append(.row(row))
        }
        return AnyView(
            PaletteTable(
                items: items, id: \.id, sizing: \.sizing, selectedID: selectedID, scroll: scroll,
                atOrigin: selectedID == rows.first?.id, topInset: metrics.spacing.xs,
                bottomInset: metrics.spacing.md, core: core
            ) { item, selected in
                AnyView(view(for: item, selected: selected).padding(.horizontal, metrics.spacing.md))
            })
    }

    private enum Item: Equatable {
        case header(String, isFirst: Bool)
        case row(Row)

        var id: String {
            switch self {
            case .header(let title, _): "header-" + title
            case .row(let row): row.id
            }
        }

        var sizing: String {
            switch self {
            case .header(_, let isFirst): isFirst ? "header-first" : "header"
            case .row: "row"
            }
        }
    }

    @ViewBuilder
    private func view(for item: Item, selected: Bool) -> some View {
        switch item {
        case .header(let title, let isFirst):
            SectionHeader(title: title, isFirst: isFirst)
        case .row(.job(let job)):
            MacTubeRowView(
                leading: .tile(job.request.kind.sfSymbol), title: job.video.title,
                subtitle: MacTubeJobText.status(of: job), trailing: MacTubeJobText.trailing(of: job),
                progress: job.isRunning && job.status != .processing ? job.fraction : nil,
                isDimmed: job.status == .cancelled, selected: selected
            )
            .contentShape(Rectangle())
            .onTapGesture { select(.job(job)) }
        case .row(.saved(let item)):
            MacTubeRowView(
                leading: .tile(item.request.kind.sfSymbol), title: item.video.title,
                subtitle: item.request.formatTitle,
                trailing: item.completedAt.formatted(.relative(presentation: .named)), selected: selected
            )
            .contentShape(Rectangle())
            .onTapGesture(count: 2) { coordinator.open(item.outputPath) }
            .onTapGesture { select(.saved(item)) }
        }
    }

    private func select(_ row: Row) {
        guard let index = rows.firstIndex(of: row) else { return }
        vm.selection = index
    }
}
