import SwiftUI

/// A playlist's items to pick from: type to filter, or type ranges such as `1-12, 18` to pick by place.
struct MacTubePlaylistScreen: PaletteScreen {
    enum Row: Identifiable, Equatable {
        case pickRange(IndexSet)
        case item(MacTubeVideo)

        var id: String {
            switch self {
            case .pickRange: "range"
            case .item(let video): video.id
            }
        }
    }

    let core: AppCore
    let vm: PaletteState

    private var coordinator: MacTubeCoordinator { core.macTubeCoordinator }
    private var session: MacTubeSession { coordinator.session }
    private var metrics: InterfaceMetrics { core.settings.interfaceSize.metrics }
    private var videos: [MacTubeVideo] { session.link?.videos ?? [] }
    private var pickedVideos: [MacTubeVideo] { videos.filter { session.picked.contains($0.id) } }

    var rows: [Row] {
        let videos = videos
        let query = vm.query.trimmingCharacters(in: .whitespacesAndNewlines)
        if let range = MacTubeSelection.indices(fromRanges: query, count: videos.count) {
            return [.pickRange(range)] + videos.map(Row.item)
        }
        guard !query.isEmpty else { return videos.map(Row.item) }
        return videos.filter {
            $0.title.localizedStandardContains(query) || $0.uploader.localizedStandardContains(query)
        }.map(Row.item)
    }

    private func row(at selection: Int) -> Row? {
        let rows = rows
        return rows.indices.contains(selection) ? rows[selection] : nil
    }

    var primaryActionTitle: String {
        if case .pickRange = row(at: vm.selection) { return String(localized: "Pick These") }
        return downloadTitle(session.kind)
    }

    private func downloadTitle(_ kind: MacTubeMediaKind) -> String {
        let count = pickedVideos.count
        return switch kind {
        case .video: String(localized: "Download \(count) Videos")
        case .audio: String(localized: "Download \(count) as Audio")
        }
    }

    func isPrimaryActionEnabled(at selection: Int) -> Bool {
        if case .pickRange = row(at: selection) { return true }
        return !session.picked.isEmpty
    }

    func activate(at selection: Int) {
        switch row(at: selection) {
        case .pickRange(let range):
            session.picked = Set(range.compactMap { videos.indices.contains($0) ? videos[$0].id : nil })
            vm.query = ""
        case .item, nil:
            download(as: session.kind)
        }
    }

    private func download(
        as kind: MacTubeMediaKind, quality: MacTubeQuality? = nil, audioFormat: MacTubeAudioFormat? = nil
    ) {
        let picked = pickedVideos
        guard !picked.isEmpty else { return }
        coordinator.download(picked, as: kind, quality: quality, audioFormat: audioFormat)
    }

    /// ⌘↵ toggles, as it does on Uninstall's list, so ↵ stays the one action for the whole pick.
    func secondary(at selection: Int) -> Bool {
        guard case .item(let video) = row(at: selection) else { return false }
        session.togglePicked(video.id)
        return true
    }

    func perform(_ shortcut: PaletteShortcut, at selection: Int) -> Bool {
        guard shortcut == .settings else { return false }
        coordinator.showSettings()
        return true
    }

    func actions(at selection: Int) -> PopoverMenuContent? {
        var items: [PopoverMenuItem] = []
        if case .item(let video) = row(at: selection) {
            let picked = session.picked.contains(video.id)
            items.append(
                PopoverMenuItem(
                    title: picked ? String(localized: "Unpick") : String(localized: "Pick"),
                    systemImage: picked ? "square" : "checkmark.square", shortcut: "⌘↵"
                ) { session.togglePicked(video.id) })
        }
        items += [
            PopoverMenuItem(title: String(localized: "Pick All"), systemImage: "checkmark.square.fill") {
                session.picked = Set(videos.map(\.id))
            },
            PopoverMenuItem(title: String(localized: "Pick None"), systemImage: "square.dashed") {
                session.picked = []
            }
        ]
        let enabled = !session.picked.isEmpty
        items += MacTubeQuality.allCases.enumerated().map { index, quality in
            PopoverMenuItem(
                title: "\(downloadTitle(.video)) · \(quality.title)", icon: .symbol(MacTubeMediaKind.video.sfSymbol),
                isEnabled: enabled, startsSection: index == 0
            ) { download(as: .video, quality: quality) }
        }
        items += MacTubeAudioFormat.allCases.enumerated().map { index, format in
            PopoverMenuItem(
                title: "\(downloadTitle(.audio)) · \(format.title)", icon: .symbol(MacTubeMediaKind.audio.sfSymbol),
                isEnabled: enabled, startsSection: index == 0
            ) { download(as: .audio, audioFormat: format) }
        }
        return PopoverMenuContent(header: session.link?.playlistTitle, items: items)
    }

    func body(selection: Int, scroll: ScrollIntent) -> AnyView {
        let rows = rows
        let selectedID = rows.indices.contains(selection) ? rows[selection].id : nil
        guard !rows.isEmpty else {
            return AnyView(EmptyResults(text: String(localized: "No videos match")))
        }
        let header = String(
            localized: "\(session.link?.playlistTitle ?? "") · \(session.picked.count) of \(videos.count) picked")
        let items = [Item.header(header)] + rows.map { Item.row($0, picked: isPicked($0)) }
        return AnyView(
            PaletteTable(
                items: items, id: \.id, sizing: \.sizing, selectedID: selectedID, scroll: scroll,
                atOrigin: selectedID == rows.first?.id, topInset: metrics.spacing.xs,
                bottomInset: metrics.spacing.md, core: core
            ) { item, selected in
                AnyView(view(for: item, selected: selected).padding(.horizontal, metrics.spacing.md))
            })
    }

    private func isPicked(_ row: Row) -> Bool {
        guard case .item(let video) = row else { return false }
        return session.picked.contains(video.id)
    }

    private enum Item: Equatable {
        case header(String)
        case row(Row, picked: Bool)

        var id: String {
            switch self {
            case .header: "header"
            case .row(let row, _): row.id
            }
        }

        var sizing: String {
            switch self {
            case .header: "header-first"
            case .row: "row"
            }
        }
    }

    @ViewBuilder
    private func view(for item: Item, selected: Bool) -> some View {
        switch item {
        case .header(let title):
            SectionHeader(title: title, isFirst: true)
        case .row(.pickRange(let range), _):
            MacTubeRowView(
                leading: .tile("checklist"), title: String(localized: "Pick \(range.count) Videos"),
                subtitle: vm.query, selected: selected
            )
            .contentShape(Rectangle())
            .onTapGesture { activate(at: 0) }
        case .row(.item(let video), let picked):
            MacTubeRowView(
                leading: .check(picked), title: video.title,
                subtitle: [video.uploader, video.durationText ?? ""].filter { !$0.isEmpty }.joined(separator: " · "),
                trailing: video.playlistIndex.map { String($0) }, isDimmed: !picked, selected: selected
            )
            .contentShape(Rectangle())
            .onTapGesture { session.togglePicked(video.id) }
        }
    }
}
