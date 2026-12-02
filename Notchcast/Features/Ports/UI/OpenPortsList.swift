import SwiftUI

struct OpenPortsList: View {
    @Environment(\.metrics) private var metrics
    @Environment(AppCore.self) private var core
    let ports: [OpenPort]
    let selectedID: OpenPort.ID?
    /// Changes only when the list should scroll, so mouse selection never yanks the position.
    let scroll: ScrollIntent
    let onSelect: (OpenPort) -> Void
    let onActivate: () -> Void
    let onActions: (OpenPort) -> Void

    var body: some View {
        PaletteTable(
            items: ports, id: \.id, sizing: { _ in "port" }, selectedID: selectedID,
            scroll: scroll, atOrigin: selectedID != nil && selectedID == ports.first?.id,
            topInset: metrics.spacing.xs, bottomInset: metrics.spacing.md, core: core
        ) { port, selected in
            AnyView(
                OpenPortRow(port: port, selected: selected)
                    .contentShape(Rectangle())
                    .onRowClick(select: { onSelect(port) }, activate: { onActivate() })
                    .onRightClick { onActions(port) }
                    .padding(.horizontal, metrics.spacing.md))
        }
    }
}

private struct OpenPortRow: View {
    @Environment(\.metrics) private var metrics
    let port: OpenPort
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
            ProcessIconView(process: port.process)
                .frame(width: metrics.size.resultRowIcon, height: metrics.size.resultRowIcon)
            VStack(alignment: .leading, spacing: metrics.spacing.xxs) {
                Text(verbatim: port.process.name)
                    .font(metrics.typography.rowTitle)
                    .lineLimit(1)
                if let name = port.name {
                    Text(verbatim: name)
                        .font(metrics.typography.rowTrailing)
                        .foregroundStyle(Theme.Colors.textTertiary)
                        .lineLimit(1)
                }
            }
            Spacer(minLength: metrics.spacing.lg)
            HStack(spacing: metrics.spacing.sm) {
                ColorDot(color: port.exposure.color)
                Text(verbatim: String(port.port))
                    .font(metrics.typography.rowTrailing.monospacedDigit())
                    .foregroundStyle(Theme.Colors.textSecondary)
            }
            .help(port.exposure.title)
        }
        .padding(.horizontal, metrics.spacing.md)
        .padding(.vertical, metrics.spacing.xxs)
        .frame(minHeight: metrics.size.rowHeight)
        .background(
            RoundedRectangle(cornerRadius: metrics.radius.row, style: .continuous)
                .fill(fill)
        )
        .armedHover($hovered)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(verbatim: port.label))
        .accessibilityValue(port.exposure.title)
        .accessibilityAddTraits(selected ? [.isSelected] : [])
    }
}

/// The app's own icon when the process lives in a bundle; a tile for a bare binary like `node`.
struct ProcessIconView: View {
    let process: ListeningProcess

    var body: some View {
        if let bundle = process.appBundlePath {
            BundleIcon(path: bundle)
        } else {
            IconTile(symbol: "terminal.fill", tint: .graphite, extent: IconCache.appIconBody)
        }
    }
}

private struct BundleIcon: View {
    @Environment(\.metrics) private var metrics
    let path: String
    @State private var image: NSImage?

    init(path: String) {
        self.path = path
        _image = State(initialValue: IconCache.cachedFitted(forFile: path))
    }

    var body: some View {
        Group {
            if let image {
                Image(nsImage: image).resizable()
            } else {
                RoundedRectangle(cornerRadius: metrics.radius.row, style: .continuous)
                    .fill(Theme.Colors.iconPlaceholder)
            }
        }
        .task(id: IconRequest(path)) {
            if let warm = IconCache.cachedFitted(forFile: path) {
                image = warm
                return
            }
            image = await IconCache.loadFittedAsync(forFile: path)
        }
    }
}
