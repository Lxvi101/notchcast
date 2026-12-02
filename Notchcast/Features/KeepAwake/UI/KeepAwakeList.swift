import SwiftUI

/// One selectable row on a Keep Awake screen; `id` is stable across renders for the table.
struct KeepAwakeRow: Equatable, Identifiable {
    enum Icon: Equatable {
        case symbol(String)
        case app(AppEntry)
    }

    let id: String
    let title: String
    var subtitle: String?
    let icon: Icon
    /// Right-aligned and quiet: a state ("Running", "Paused") or a moment.
    var trailing: String?
    var isChecked = false
}

/// The rows grouped under headers; headers are drawn, never selected, so selection counts rows only.
struct KeepAwakeSection: Equatable {
    let title: String
    let rows: [KeepAwakeRow]
}

/// Every Keep Awake screen's list, on `PaletteTable` like the launcher's own.
struct KeepAwakeList: View {
    @Environment(\.metrics) private var metrics
    let sections: [KeepAwakeSection]
    let selectedID: String?
    let scroll: ScrollIntent
    let core: AppCore
    let onActivate: (KeepAwakeRow) -> Void

    private enum Item: Equatable {
        case header(String, isFirst: Bool)
        case row(KeepAwakeRow)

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

    private var items: [Item] {
        sections.filter { !$0.rows.isEmpty }.enumerated().flatMap { index, section in
            [Item.header(section.title, isFirst: index == 0)] + section.rows.map(Item.row)
        }
    }

    var body: some View {
        let items = items
        PaletteTable(
            items: items, id: \.id, sizing: \.sizing, selectedID: selectedID, scroll: scroll,
            atOrigin: selectedID == sections.lazy.flatMap(\.rows).first?.id,
            topInset: metrics.spacing.xs, bottomInset: metrics.spacing.md, core: core
        ) { item, selected in
            AnyView(view(for: item, selected: selected).padding(.horizontal, metrics.spacing.md))
        }
    }

    @ViewBuilder
    private func view(for item: Item, selected: Bool) -> some View {
        switch item {
        case .header(let title, let isFirst):
            SectionHeader(title: title, isFirst: isFirst)
        case .row(let row):
            KeepAwakeRowView(row: row, selected: selected)
                .contentShape(Rectangle())
                .onTapGesture { onActivate(row) }
        }
    }
}

private struct KeepAwakeRowView: View {
    @Environment(\.metrics) private var metrics
    let row: KeepAwakeRow
    let selected: Bool
    @State private var hovered = false

    private var fill: Color {
        if selected { return Theme.Colors.selection }
        if hovered { return Theme.Colors.rowHover }
        return .clear
    }

    var body: some View {
        HStack(spacing: metrics.spacing.lg) {
            icon
                .frame(width: metrics.size.resultRowIcon, height: metrics.size.resultRowIcon)
            Text(row.title)
                .font(metrics.typography.rowTitle)
                .lineLimit(1)
            if let subtitle = row.subtitle {
                Text(subtitle)
                    .font(metrics.typography.rowTrailing)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
            Spacer(minLength: metrics.spacing.md)
            if let trailing = row.trailing {
                Text(trailing)
                    .font(metrics.typography.rowTrailing)
                    .foregroundStyle(Theme.Colors.textTertiary)
                    .lineLimit(1)
            }
            if row.isChecked {
                Image(systemName: "checkmark")
                    .font(metrics.typography.rowTrailing)
                    .foregroundStyle(.secondary)
            }
        }
        .padding(.horizontal, metrics.spacing.md)
        .padding(.vertical, metrics.spacing.xxs)
        .frame(minHeight: metrics.size.rowHeight)
        .background(RoundedRectangle(cornerRadius: metrics.radius.row, style: .continuous).fill(fill))
        .armedHover($hovered)
        .accessibilityElement(children: .combine)
        .accessibilityLabel(row.title)
        .accessibilityValue([row.subtitle, row.trailing].compactMap { $0 }.joined(separator: ", "))
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

    @ViewBuilder
    private var icon: some View {
        switch row.icon {
        case .symbol(let symbol):
            IconTile(symbol: symbol, tint: SettingsTab.keepAwake.tint, extent: IconCache.appIconBody)
        case .app(let entry):
            AppIconView(app: entry, pointSize: metrics.size.resultRowIcon)
        }
    }
}
