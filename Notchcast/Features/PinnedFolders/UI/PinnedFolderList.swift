import SwiftUI

/// What one row draws, resolved by the screen so the row reads nothing itself.
struct PinnedFolderRow: Equatable, Identifiable {
    let folder: PinnedFolder
    let name: String
    let path: String

    var id: String { folder.id }
}

/// Pinned Folders' list, on `PaletteTable` like the launcher's own; the first ten carry ⌘1…⌘0.
struct PinnedFolderList: View {
    @Environment(\.metrics) private var metrics
    let rows: [PinnedFolderRow]
    let selectedID: String?
    let scroll: ScrollIntent
    let core: AppCore
    let onSelect: (String) -> Void
    let onActivate: (String) -> Void
    let onActions: (String) -> Void

    private enum Item: Equatable {
        case header
        case row(PinnedFolderRow, slot: Character?)

        var id: String {
            switch self {
            case .header: "header"
            case .row(let row, _): row.id
            }
        }

        var sizing: String {
            switch self {
            case .header: "header"
            case .row: "row"
            }
        }
    }

    var body: some View {
        let items =
            [Item.header]
            + rows.enumerated().map { index, row in Item.row(row, slot: FavoriteSlots.digit(at: index)) }
        PaletteTable(
            items: items, id: \.id, sizing: \.sizing, selectedID: selectedID, scroll: scroll,
            atOrigin: selectedID == rows.first?.id,
            topInset: metrics.spacing.xs, bottomInset: metrics.spacing.md, core: core
        ) { item, selected in
            AnyView(view(for: item, selected: selected).padding(.horizontal, metrics.spacing.md))
        }
    }

    @ViewBuilder
    private func view(for item: Item, selected: Bool) -> some View {
        switch item {
        case .header:
            SectionHeader(title: String(localized: "Pinned Folders"), isFirst: true)
        case .row(let row, let slot):
            PinnedFolderRowView(row: row, slot: slot, selected: selected)
                .contentShape(Rectangle())
                .onRowClick(select: { onSelect(row.id) }, activate: { onActivate(row.id) })
                .onRightClick { onActions(row.id) }
        }
    }
}

private struct PinnedFolderRowView: View {
    @Environment(\.metrics) private var metrics
    let row: PinnedFolderRow
    let slot: Character?
    let selected: Bool
    @State private var image: NSImage?
    @State private var hovered = false

    init(row: PinnedFolderRow, slot: Character?, selected: Bool) {
        self.row = row
        self.slot = slot
        self.selected = selected
        _image = State(initialValue: IconCache.cachedFitted(forFile: Self.expanded(row.path)))
    }

    private static func expanded(_ path: String) -> String { (path as NSString).expandingTildeInPath }

    private var fill: Color {
        if selected { return Theme.Colors.selection }
        if hovered { return Theme.Colors.rowHover }
        return .clear
    }

    var body: some View {
        HStack(spacing: metrics.spacing.lg) {
            Group {
                if let image {
                    Image(nsImage: image).resizable()
                } else {
                    RoundedRectangle(cornerRadius: metrics.radius.thumbnail, style: .continuous)
                        .fill(Theme.Colors.iconPlaceholder)
                }
            }
            .frame(width: metrics.size.resultRowIcon, height: metrics.size.resultRowIcon)
            Text(row.name)
                .font(metrics.typography.rowTitle)
                .lineLimit(1)
                .layoutPriority(1)
            Spacer(minLength: metrics.spacing.md)
            SlotChordReveal(slot: slot) {
                Text(row.path)
                    .font(metrics.typography.rowTrailing)
                    .foregroundStyle(Theme.Colors.textTertiary)
                    .lineLimit(1)
                    .truncationMode(.middle)
            }
        }
        .padding(.horizontal, metrics.spacing.md)
        .padding(.vertical, metrics.spacing.xxs)
        .frame(minHeight: metrics.size.rowHeight)
        .background(RoundedRectangle(cornerRadius: metrics.radius.row, style: .continuous).fill(fill))
        .armedHover($hovered)
        .accessibilityElement(children: .combine)
        .accessibilityLabel(row.name)
        .accessibilityValue(row.path)
        .accessibilityAddTraits(selected ? .isSelected : [])
        .task(id: row.path) {
            let path = Self.expanded(row.path)
            if let warm = IconCache.cachedFitted(forFile: path) {
                image = warm
                return
            }
            image = await IconCache.loadFittedAsync(forFile: path)
        }
    }
}
