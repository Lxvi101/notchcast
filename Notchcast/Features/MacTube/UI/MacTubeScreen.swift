import SwiftUI

/// Download Video and Download Audio: the search field is the link, the rows are what to save it as.
struct MacTubeScreen: PaletteScreen {
    let core: AppCore
    let vm: PaletteState

    private var coordinator: MacTubeCoordinator { core.macTubeCoordinator }
    private var settings: AppSettings { core.settings }
    private var metrics: InterfaceMetrics { settings.interfaceSize.metrics }
    private var session: MacTubeSession { coordinator.session }
    private var url: URL? { MacTubeURLPolicy.link(in: vm.query) }

    /// The lookup answering the link on screen; an older one is never shown under a newer link.
    private var lookup: MacTubeSession.Lookup? {
        guard let url, let lookup = session.lookup, lookup.url == url else { return nil }
        return lookup
    }

    private var needsYtDlp: Bool { coordinator.tools.scannedAt != nil && !coordinator.tools.hasYtDlp }

    private var activeCount: Int { coordinator.store.jobs.count(where: \.isActive) }

    var rows: [MacTubeLinkRow] {
        if needsYtDlp { return [.install] }
        guard url != nil else { return activeCount > 0 ? [.showDownloads(active: activeCount)] : [] }
        switch lookup {
        case .found(_, let link):
            let kinds: [MacTubeMediaKind] = session.kind == .video ? [.video, .audio] : [.audio, .video]
            return (link.isPlaylist ? [.pickVideos(count: link.videos.count)] : []) + kinds.flatMap(options)
        case .failed(_, let failure):
            var rows: [MacTubeLinkRow] = []
            if failure.kind == .signInRequired, !session.usesChromeSignIn { rows.append(.retry(chromeSignIn: true)) }
            if failure.isRetryable { rows.append(.retry(chromeSignIn: false)) }
            return rows
        case .reading, nil:
            return []
        }
    }

    private func options(_ kind: MacTubeMediaKind) -> [MacTubeLinkRow] {
        switch kind {
        case .video: MacTubeQuality.allCases.map(MacTubeLinkRow.video)
        case .audio: MacTubeAudioFormat.allCases.map(MacTubeLinkRow.audio)
        }
    }

    private func isDefault(_ row: MacTubeLinkRow) -> Bool {
        switch row {
        case .video(let quality): quality == settings.macTubeQuality
        case .audio(let format): format == settings.macTubeAudioFormat
        default: false
        }
    }

    /// The pane's default for the command's kind, or the playlist picker leading a playlist.
    var landingSelection: Int {
        let rows = rows
        guard lookup?.isPlaylist != true else { return 0 }
        let lead: MacTubeLinkRow =
            session.kind == .video ? .video(settings.macTubeQuality) : .audio(settings.macTubeAudioFormat)
        return rows.firstIndex(of: lead) ?? 0
    }

    var primaryActionTitle: String {
        row(at: vm.selection)?.primaryActionTitle ?? String(localized: "Download")
    }

    private func row(at selection: Int) -> MacTubeLinkRow? {
        let rows = rows
        return rows.indices.contains(selection) ? rows[selection] : nil
    }

    func activate(at selection: Int) {
        guard let row = row(at: selection) else { return }
        switch row {
        case .install: Task { await coordinator.installYtDlp() }
        case .video(let quality):
            guard let link = session.link else { return }
            coordinator.download(link.videos, as: .video, quality: quality)
        case .audio(let format):
            guard let link = session.link else { return }
            coordinator.download(link.videos, as: .audio, audioFormat: format)
        case .pickVideos: coordinator.showPlaylist()
        case .retry(let chromeSignIn): coordinator.lookUp(vm.query, chromeSignIn: chromeSignIn, force: true)
        case .showDownloads: coordinator.showDownloads()
        }
    }

    func secondary(at selection: Int) -> Bool { false }

    func perform(_ shortcut: PaletteShortcut, at selection: Int) -> Bool {
        switch shortcut {
        case .settings:
            coordinator.showSettings()
            return true
        case .copyPath:
            guard let video = linkVideo else { return false }
            coordinator.copyLink(video)
            return true
        case .openInApp:
            guard let video = linkVideo else { return false }
            coordinator.openPage(video)
            return true
        default:
            return false
        }
    }

    /// The link itself as an item, so Copy and Open act on what was typed, playlist or not.
    private var linkVideo: MacTubeVideo? {
        guard let url = lookup?.url else { return nil }
        return MacTubeVideo(id: url.absoluteString, title: "", uploader: "", duration: nil, pageURL: url.absoluteString)
    }

    func actions(at selection: Int) -> PopoverMenuContent? {
        guard let row = row(at: selection) else { return nil }
        var items = [
            PopoverMenuItem(title: row.primaryActionTitle, systemImage: symbol(for: row), shortcut: "↵") {
                activate(at: selection)
            }
        ]
        if let video = linkVideo {
            items += [
                PopoverMenuItem(
                    title: String(localized: "Copy Link"), systemImage: "link", startsSection: true,
                    shortcut: "⌃⌘C"
                ) { coordinator.copyLink(video) },
                PopoverMenuItem(title: String(localized: "Open in Browser"), systemImage: "safari", shortcut: "⌘O") {
                    coordinator.openPage(video)
                }
            ]
        }
        items += [
            PopoverMenuItem(
                title: CommandID.macTubeDownloads.name, systemImage: CommandID.macTubeDownloads.sfSymbol,
                startsSection: true
            ) { coordinator.showDownloads() },
            PopoverMenuItem(title: String(localized: "MacTube Settings…"), systemImage: "gearshape", shortcut: "⌥⌘,") {
                coordinator.showSettings()
            }
        ]
        return PopoverMenuContent(header: session.link?.playlistTitle ?? session.link?.videos.first?.title, items: items)
    }

    func body(selection: Int, scroll: ScrollIntent) -> AnyView {
        let rows = rows
        let selectedID = rows.indices.contains(selection) ? rows[selection].id : nil
        return AnyView(
            content(rows: rows, selectedID: selectedID, scroll: scroll)
                .onChange(of: vm.query, initial: true) { coordinator.lookUp(vm.query) }
                // A result lands after the list did, so the highlight moves to the default then.
                .onChange(of: lookup) {
                    vm.selection = landingSelection
                    vm.followToken = UUID()
                })
    }

    @ViewBuilder
    private func content(rows: [MacTubeLinkRow], selectedID: String?, scroll: ScrollIntent) -> some View {
        let items = items(for: rows)
        if items.isEmpty {
            emptyState
        } else {
            PaletteTable(
                items: items, id: \.id, sizing: \.sizing, selectedID: selectedID, scroll: scroll,
                atOrigin: selectedID == rows.first?.id, topInset: metrics.spacing.xs,
                bottomInset: metrics.spacing.md, core: core
            ) { item, selected in
                AnyView(view(for: item, selected: selected).padding(.horizontal, metrics.spacing.md))
            }
        }
    }

    @ViewBuilder
    private var emptyState: some View {
        if vm.query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            EmptyResults(
                text: String(localized: "Paste a video or playlist link"),
                detail: String(localized: "MacTube saves videos, playlists and audio with yt-dlp."),
                systemImage: "link")
        } else if url == nil {
            EmptyResults(
                text: String(localized: "Not a link MacTube can download"),
                detail: String(localized: "Enter an address that starts with http:// or https://."),
                systemImage: "link")
        } else if coordinator.tools.scannedAt == nil {
            MacTubeWaitingView(text: String(localized: "Looking for yt-dlp…"))
        } else {
            MacTubeWaitingView(text: String(localized: "Reading link…"))
        }
    }

    private enum Item: Equatable {
        case card(symbol: String, title: String, detail: String, isFailure: Bool)
        case header(String, isFirst: Bool)
        case row(MacTubeLinkRow, isDefault: Bool)

        var id: String {
            switch self {
            case .card: "card"
            case .header(let title, _): "header-" + title
            case .row(let row, _): row.id
            }
        }

        var sizing: String {
            switch self {
            case .card(_, let title, let detail, _): "card-" + title + detail
            case .header(_, let isFirst): isFirst ? "header-first" : "header"
            case .row: "row"
            }
        }
    }

    private func items(for rows: [MacTubeLinkRow]) -> [Item] {
        if needsYtDlp {
            return [
                .card(
                    symbol: "arrow.down.circle.fill", title: String(localized: "MacTube needs yt-dlp"),
                    detail: String(
                        localized: """
                            yt-dlp does the downloading. Install its official macOS build into Notchcast, \
                            or install it with Homebrew.
                            """),
                    isFailure: true),
                .row(.install, isDefault: false)
            ]
        }
        switch lookup {
        case .found(_, let link):
            return [card(for: link)] + sectioned(rows, isPlaylist: link.isPlaylist)
        case .failed(_, let failure):
            let card = Item.card(
                symbol: "exclamationmark.triangle.fill", title: failure.title, detail: failure.message,
                isFailure: true)
            return [card] + rows.map { .row($0, isDefault: false) }
        case .reading, nil:
            return rows.map { .row($0, isDefault: false) }
        }
    }

    private func card(for link: MacTubeLink) -> Item {
        guard let title = link.playlistTitle else {
            let video = link.videos[0]
            let detail = [video.uploader.isEmpty ? video.host : video.uploader, video.durationText ?? ""]
                .filter { !$0.isEmpty }.joined(separator: " · ")
            return .card(symbol: "play.rectangle.fill", title: video.title, detail: detail, isFailure: false)
        }
        return .card(
            symbol: "list.and.film", title: title,
            detail: String(localized: "Playlist · \(link.videos.count) videos"), isFailure: false)
    }

    /// Headers go above each kind's first row, so a reader sees what a quality row will save.
    private func sectioned(_ rows: [MacTubeLinkRow], isPlaylist: Bool) -> [Item] {
        var items: [Item] = []
        var lastKind: MacTubeMediaKind?
        for row in rows {
            let kind: MacTubeMediaKind? =
                switch row {
                case .video: .video
                case .audio: .audio
                default: nil
                }
            if let kind, kind != lastKind {
                items.append(.header(header(for: kind, isPlaylist: isPlaylist), isFirst: false))
                lastKind = kind
            }
            items.append(.row(row, isDefault: isDefault(row)))
        }
        return items
    }

    private func header(for kind: MacTubeMediaKind, isPlaylist: Bool) -> String {
        switch (kind, isPlaylist) {
        case (.video, false): String(localized: "Save as Video")
        case (.audio, false): String(localized: "Save as Audio")
        case (.video, true): String(localized: "Save All as Video")
        case (.audio, true): String(localized: "Save All as Audio")
        }
    }

    private func symbol(for row: MacTubeLinkRow) -> String {
        switch row {
        case .install: "arrow.down.circle.fill"
        case .video: MacTubeMediaKind.video.sfSymbol
        case .audio: MacTubeMediaKind.audio.sfSymbol
        case .pickVideos: "checklist"
        case .retry: "arrow.clockwise.circle.fill"
        case .showDownloads: CommandID.macTubeDownloads.sfSymbol
        }
    }

    @ViewBuilder
    private func view(for item: Item, selected: Bool) -> some View {
        switch item {
        case .card(let symbol, let title, let detail, let isFailure):
            MacTubeCardView(symbol: symbol, title: title, detail: detail, isFailure: isFailure)
        case .header(let title, let isFirst):
            SectionHeader(title: title, isFirst: isFirst)
        case .row(let row, let isDefault):
            MacTubeRowView(
                leading: .tile(symbol(for: row)), title: title(for: row), subtitle: subtitle(for: row),
                trailing: isDefault ? String(localized: "Default") : nil, selected: selected
            )
            .contentShape(Rectangle())
            .onTapGesture {
                guard let index = rows.firstIndex(of: row) else { return }
                activate(at: index)
            }
        }
    }

    private func title(for row: MacTubeLinkRow) -> String {
        switch row {
        case .install: String(localized: "Install yt-dlp")
        case .video(let quality): quality.title
        case .audio(let format): format.title
        case .pickVideos: String(localized: "Choose Videos…")
        case .retry(let chromeSignIn):
            chromeSignIn ? String(localized: "Try with Chrome Sign-In") : String(localized: "Try Again")
        case .showDownloads: CommandID.macTubeDownloads.name
        }
    }

    private func subtitle(for row: MacTubeLinkRow) -> String? {
        switch row {
        case .install: String(localized: "The official macOS build, checked against its published checksum")
        case .pickVideos(let count): String(localized: "Pick from \(count) videos")
        case .retry(true): String(localized: "Uses the sign-in Chrome already has")
        case .showDownloads(let active): String(localized: "\(active) in progress")
        case .video, .audio, .retry: nil
        }
    }
}

private extension MacTubeSession.Lookup {
    var isPlaylist: Bool {
        guard case .found(_, let link) = self else { return false }
        return link.isPlaylist
    }
}
