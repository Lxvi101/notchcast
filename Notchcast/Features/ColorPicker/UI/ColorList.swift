import SwiftUI

/// One row of a Color Picker list; `section` heads a run of rows that share it.
struct ColorListItem: Identifiable, Equatable {
    let id: String
    let color: ColorValue
    let title: String
    var subtitle: String?
    var accessory: String?
    var section: String?
    var isFavorite = false
    var isChecked = false
}

/// Every Color Picker screen's list: swatch rows on `PaletteTable`, headed where sections change.
struct ColorList: View {
    @Environment(\.metrics) private var metrics
    let items: [ColorListItem]
    let selectedID: String?
    let scroll: ScrollIntent
    let core: AppCore
    let onSelect: (ColorListItem) -> Void
    let onActivate: (ColorListItem) -> Void
    let onActions: (ColorListItem) -> Void

    private enum Row: Equatable {
        case header(String, isFirst: Bool)
        case item(ColorListItem)

        var id: String {
            switch self {
            case .header(let title, _): return "header-" + title
            case .item(let item): return item.id
            }
        }

        var sizing: String {
            switch self {
            case .header(_, let isFirst): return isFirst ? "header-first" : "header"
            case .item: return "item"
            }
        }
    }

    private var rows: [Row] {
        var rows: [Row] = []
        var current: String?
        for item in items {
            if let section = item.section, section != current {
                rows.append(.header(section, isFirst: rows.isEmpty))
            }
            current = item.section
            rows.append(.item(item))
        }
        return rows
    }

    var body: some View {
        PaletteTable(
            items: rows, id: \.id, sizing: \.sizing, selectedID: selectedID, scroll: scroll,
            atOrigin: selectedID != nil && selectedID == items.first?.id,
            topInset: metrics.spacing.xs, bottomInset: metrics.spacing.md, core: core
        ) { row, selected in
            AnyView(view(for: row, selected: selected).padding(.horizontal, metrics.spacing.md))
        }
    }

    @ViewBuilder
    private func view(for row: Row, selected: Bool) -> some View {
        switch row {
        case .header(let title, let isFirst):
            SectionHeader(title: title, isFirst: isFirst)
        case .item(let item):
            ColorRow(item: item, selected: selected)
                .contentShape(Rectangle())
                .onRightClick { onActions(item) }
                .onRowClick(select: { onSelect(item) }, activate: { onActivate(item) })
        }
    }
}

private struct ColorRow: View {
    @Environment(\.metrics) private var metrics
    let item: ColorListItem
    let selected: Bool
    @State private var hovered = false

    /// Selection wins over hover when a row is both; otherwise hover shows its fainter layer.
    private var fill: Color {
        if selected { return Theme.Colors.selection }
        if hovered { return Theme.Colors.rowHover }
        return .clear
    }

    var body: some View {
        HStack(spacing: metrics.spacing.lg) {
            ColorSwatch(color: item.color)
                .frame(width: swatchSide, height: swatchSide)
                .frame(width: metrics.size.resultRowIcon, height: metrics.size.resultRowIcon)
            Text(item.title).font(metrics.typography.rowTitle).lineLimit(1)
            if let subtitle = item.subtitle {
                Text(subtitle)
                    .font(metrics.typography.rowTitle)
                    .foregroundStyle(Theme.Colors.textSecondary)
                    .lineLimit(1)
                    .truncationMode(.tail)
            }
            Spacer(minLength: metrics.spacing.sm)
            if let accessory = item.accessory {
                Text(accessory)
                    .font(metrics.typography.rowTitle)
                    .foregroundStyle(Theme.Colors.textTertiary)
                    .lineLimit(1)
            }
            if item.isFavorite {
                SymbolImage(name: "star.fill", size: metrics.size.menuIcon)
                    .foregroundStyle(Theme.Colors.textTertiary)
                    .accessibilityLabel("Favorite")
            }
            if item.isChecked {
                SymbolImage(name: "checkmark.circle.fill", size: metrics.size.menuIcon)
                    .foregroundStyle(.tint)
                    .accessibilityLabel("Selected")
            }
        }
        .padding(.horizontal, metrics.spacing.md)
        .padding(.vertical, metrics.spacing.xxs)
        .frame(minHeight: metrics.size.rowHeight)
        .background(RoundedRectangle(cornerRadius: metrics.radius.row, style: .continuous).fill(fill))
        .armedHover($hovered)
        .accessibilityElement(children: .combine)
    }

    private var swatchSide: CGFloat { metrics.size.resultRowIcon * IconCache.appIconExtent }
}

/// The selected colour, large, with what it is called beneath it.
struct ColorDetailPane: View {
    @Environment(\.metrics) private var metrics
    let color: ColorValue?
    let title: String
    var lines: [String] = []

    /// Fixed at any pane width, as the clipboard's colour preview is.
    private static let swatchSize = CGSize(width: 220, height: 130)

    var body: some View {
        VStack(spacing: metrics.spacing.lg) {
            if let color {
                ColorSwatch(color: color, cornerRadius: metrics.radius.card)
                    .frame(width: Self.swatchSize.width, height: Self.swatchSize.height)
                Text(title)
                    .font(.system(.subheadline, design: .monospaced))
                    .lineLimit(1)
                    .truncationMode(.middle)
                ForEach(lines, id: \.self) { line in
                    Text(line)
                        .font(metrics.typography.rowTitle)
                        .foregroundStyle(Theme.Colors.textSecondary)
                        .lineLimit(1)
                        .truncationMode(.tail)
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .padding(.top, metrics.spacing.xxl)
        .padding(.horizontal, metrics.spacing.lg)
    }
}

/// The list beside its detail pane, split the way the clipboard's is.
struct ColorListLayout<Detail: View>: View {
    @Environment(\.metrics) private var metrics
    let list: ColorList
    @ViewBuilder let detail: () -> Detail

    var body: some View {
        HStack(spacing: 0) {
            list.frame(width: metrics.size.clipboardListWidth)
            Rectangle().fill(Theme.Colors.separator).frame(width: Theme.Size.hairline)
            detail()
        }
    }
}
