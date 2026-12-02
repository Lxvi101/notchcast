import SwiftUI

/// One row of a Skills list, as the table compares it: equal items keep their hosted view.
struct SkillsListItem: Equatable, Identifiable {
    enum Badge: Equatable {
        case installed
        case conflict
        case update
        case disabled
    }

    let id: String
    var symbol = "hammer.fill"
    var tint: IconTint = .orange
    let title: String
    var subtitle: String?
    var trailing: String?
    var trailingSymbol: String?
    var badge: Badge?
}

/// A Skills list on the recycling table, with section headers between groups of rows.
struct SkillsList: View {
    @Environment(\.metrics) private var metrics
    @Environment(AppCore.self) private var core
    let sections: [(title: String, items: [SkillsListItem])]
    let selectedID: String?
    let scroll: ScrollIntent
    let onSelect: (String) -> Void
    let onActivate: (String) -> Void
    let onActions: (String) -> Void

    private enum Row: Equatable {
        case header(String, isFirst: Bool)
        case item(SkillsListItem)

        var id: String {
            switch self {
            case .header(let title, _): "header-" + title
            case .item(let item): item.id
            }
        }

        var sizing: String {
            switch self {
            case .header(_, let isFirst): isFirst ? "header-first" : "header"
            case .item: "item"
            }
        }
    }

    private var rows: [Row] {
        var rows: [Row] = []
        for section in sections where !section.items.isEmpty {
            rows.append(.header(section.title, isFirst: rows.isEmpty))
            rows += section.items.map(Row.item)
        }
        return rows
    }

    var body: some View {
        let rows = rows
        let firstItem = sections.first { !$0.items.isEmpty }?.items.first?.id
        PaletteTable(
            items: rows, id: \.id, sizing: \.sizing, selectedID: selectedID, scroll: scroll,
            atOrigin: selectedID != nil && selectedID == firstItem,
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
            SkillsRow(item: item, selected: selected)
                .contentShape(Rectangle())
                .onTapGesture { onSelect(item.id) }
                .simultaneousGesture(TapGesture(count: 2).onEnded { onActivate(item.id) })
                .onRightClick { onActions(item.id) }
        }
    }
}

private struct SkillsRow: View {
    @Environment(\.metrics) private var metrics
    let item: SkillsListItem
    let selected: Bool
    @State private var hovered = false

    private var fill: Color {
        if selected { return Theme.Colors.selection }
        if hovered { return Theme.Colors.rowHover }
        return .clear
    }

    var body: some View {
        HStack(spacing: metrics.spacing.lg) {
            IconTile(symbol: item.symbol, tint: item.badge == .disabled ? .gray : item.tint, extent: IconCache.appIconBody)
                .frame(width: metrics.size.resultRowIcon, height: metrics.size.resultRowIcon)
            Text(verbatim: item.title)
                .font(metrics.typography.rowTitle)
                .lineLimit(1)
            if let subtitle = item.subtitle {
                Text(verbatim: subtitle)
                    .font(metrics.typography.rowTrailing)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .truncationMode(.middle)
            }
            Spacer(minLength: metrics.spacing.lg)
            if let badge = item.badge { BadgeGlyph(badge: badge) }
            if let trailing = item.trailing {
                HStack(spacing: metrics.spacing.xxs) {
                    if let symbol = item.trailingSymbol { Image(systemName: symbol).imageScale(.small) }
                    Text(verbatim: trailing).lineLimit(1)
                }
                .font(metrics.typography.rowTrailing)
                .foregroundStyle(Theme.Colors.textTertiary)
            }
        }
        .padding(.horizontal, metrics.spacing.md)
        .padding(.vertical, metrics.spacing.xxs)
        .frame(minHeight: metrics.size.rowHeight)
        .background(RoundedRectangle(cornerRadius: metrics.radius.row, style: .continuous).fill(fill))
        .armedHover($hovered)
        .accessibilityElement(children: .combine)
    }
}

private struct BadgeGlyph: View {
    let badge: SkillsListItem.Badge

    var body: some View {
        switch badge {
        case .installed:
            Image(systemName: "checkmark.circle.fill").foregroundStyle(Theme.Colors.success)
                .help(String(localized: "Installed"))
                .accessibilityLabel(String(localized: "Installed"))
        case .conflict:
            Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(Theme.Colors.warning)
                .help(String(localized: "Installed from another source"))
                .accessibilityLabel(String(localized: "Installed from another source"))
        case .update:
            Image(systemName: "arrow.clockwise.circle.fill").foregroundStyle(Theme.Colors.warning)
                .help(String(localized: "Update available"))
                .accessibilityLabel(String(localized: "Update available"))
        case .disabled:
            Image(systemName: "pause.circle.fill").foregroundStyle(Theme.Colors.textTertiary)
                .help(String(localized: "Disabled"))
                .accessibilityLabel(String(localized: "Disabled"))
        }
    }
}

/// A label and its value, a link when it has somewhere to go.
struct SkillsInfoRow: Identifiable {
    let label: String
    let value: String
    var url: URL?
    var tone: Color?

    var id: String { label + "|" + value }
}

/// The metadata block beside or under a skill's text; groups are divided by hairlines.
struct SkillsInfoPanel: View {
    @Environment(\.metrics) private var metrics
    @Environment(\.openURL) private var openURL
    let groups: [[SkillsInfoRow]]

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            let groups = groups.filter { !$0.isEmpty }
            ForEach(Array(groups.enumerated()), id: \.offset) { index, rows in
                if index > 0 {
                    Rectangle().fill(Theme.Colors.separator).frame(height: Theme.Size.hairline)
                        .padding(.vertical, metrics.spacing.xs)
                }
                ForEach(rows) { row in
                    VStack(alignment: .leading, spacing: metrics.spacing.xxs) {
                        Text(verbatim: row.label)
                            .foregroundStyle(.secondary)
                        valueView(row)
                    }
                    .font(metrics.typography.keyCap)
                    .padding(.vertical, metrics.spacing.xxs)
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
            }
        }
    }

    @ViewBuilder
    private func valueView(_ row: SkillsInfoRow) -> some View {
        if let url = row.url {
            Button {
                openURL(url)
            } label: {
                Text(verbatim: row.value).foregroundStyle(Color.accentColor).multilineTextAlignment(.leading)
            }
            .buttonStyle(.plain)
            .help(url.absoluteString)
        } else {
            Text(verbatim: row.value)
                .foregroundStyle(row.tone ?? Theme.Colors.textPrimary)
                .textSelection(.enabled)
                .fixedSize(horizontal: false, vertical: true)
        }
    }
}

/// A SKILL.md body as rendered Markdown, the way chat answers render.
struct SkillMarkdownView: View {
    let markdown: String

    var body: some View {
        ChatMarkdownText(blocks: MarkdownBlock.parse(markdown, midStream: false))
    }
}

/// Skill text on the left, its metadata on the right, each scrolling on its own.
struct SkillDetailLayout<Info: View>: View {
    @Environment(\.metrics) private var metrics
    let markdown: String?
    let placeholder: String
    let isLoading: Bool
    @ViewBuilder let info: () -> Info

    var body: some View {
        HStack(spacing: 0) {
            ScrollView {
                Group {
                    if let markdown, !markdown.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                        SkillMarkdownView(markdown: markdown)
                    } else {
                        Text(verbatim: isLoading ? String(localized: "Loading…") : placeholder)
                            .foregroundStyle(.secondary)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .topLeading)
                .padding(metrics.spacing.lg)
            }
            .thinScrollbar()
            Rectangle().fill(Theme.Colors.separator).frame(width: Theme.Size.hairline)
            ScrollView {
                info()
                    .padding(metrics.spacing.lg)
            }
            .thinScrollbar()
            .frame(width: metrics.size.clipboardListWidth)
        }
    }
}
