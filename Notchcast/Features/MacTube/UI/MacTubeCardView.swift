import SwiftUI

/// The item a link resolved to, or why it did not, above the rows that act on it.
struct MacTubeCardView: View {
    @Environment(\.metrics) private var metrics
    let symbol: String
    let title: String
    let detail: String
    var isFailure = false

    var body: some View {
        HStack(alignment: .top, spacing: metrics.spacing.lg) {
            IconTile(
                symbol: symbol, tint: isFailure ? .gray : SettingsTab.macTube.tint,
                extent: IconCache.appIconBody
            )
            .frame(width: metrics.size.resultRowIcon, height: metrics.size.resultRowIcon)
            VStack(alignment: .leading, spacing: metrics.spacing.xxs) {
                Text(title)
                    .font(metrics.typography.rowTitle.weight(.semibold))
                    .lineLimit(2)
                Text(detail)
                    .font(metrics.typography.rowTrailing)
                    .foregroundStyle(.secondary)
                    .lineLimit(3)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 0)
        }
        .padding(metrics.spacing.md)
        .background(
            RoundedRectangle(cornerRadius: metrics.radius.row, style: .continuous)
                .fill(Theme.Colors.cardFill)
        )
        .overlay(
            RoundedRectangle(cornerRadius: metrics.radius.row, style: .continuous)
                .strokeBorder(Theme.Colors.cardStroke)
        )
        .padding(.horizontal, metrics.spacing.md)
        .padding(.bottom, metrics.spacing.xs)
        .accessibilityElement(children: .combine)
    }
}
