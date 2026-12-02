import SwiftUI

/// The one row every MacTube list draws: the launcher's row grammar, plus an optional progress bar.
struct MacTubeRowView: View {
    enum Leading: Equatable {
        case tile(String)
        /// A playlist item's pick, drawn in the icon slot so titles still line up.
        case check(Bool)
    }

    @Environment(\.metrics) private var metrics
    let leading: Leading
    let title: String
    var subtitle: String?
    var trailing: String?
    /// Nil hides the bar; a value draws it beside the trailing text.
    var progress: Double?
    var isDimmed = false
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
            Text(title)
                .font(metrics.typography.rowTitle)
                .lineLimit(1)
                .layoutPriority(1)
            if let subtitle {
                Text(subtitle)
                    .font(metrics.typography.rowTrailing)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
            Spacer(minLength: metrics.spacing.md)
            if let progress {
                MacTubeProgressBar(fraction: progress)
                    .frame(width: metrics.scaled(Self.progressWidth))
            }
            if let trailing {
                Text(trailing)
                    .font(metrics.typography.rowTrailing)
                    .foregroundStyle(Theme.Colors.textTertiary)
                    .lineLimit(1)
                    .monospacedDigit()
            }
        }
        .opacity(isDimmed ? 0.5 : 1)
        .padding(.horizontal, metrics.spacing.md)
        .padding(.vertical, metrics.spacing.xxs)
        .frame(minHeight: metrics.size.rowHeight)
        .background(
            RoundedRectangle(cornerRadius: metrics.radius.row, style: .continuous)
                .fill(fill)
        )
        .armedHover($hovered)
        .accessibilityElement(children: .combine)
    }

    @ViewBuilder
    private var icon: some View {
        switch leading {
        case .tile(let symbol):
            IconTile(symbol: symbol, tint: SettingsTab.macTube.tint, extent: IconCache.appIconBody)
        case .check(let picked):
            SymbolImage(
                name: picked ? "checkmark.square.fill" : "square", size: metrics.scaled(Self.checkSize),
                monochrome: true
            )
            .foregroundStyle(picked ? Theme.Colors.textPrimary : Theme.Colors.textTertiary)
            .accessibilityLabel(picked ? Text("Picked") : Text("Not picked"))
        }
    }

    private static let progressWidth: CGFloat = 72
    private static let checkSize: CGFloat = 16
}
