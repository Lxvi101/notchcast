import SwiftUI

/// Where the search row stops in the compact bar, so it never runs under a shortcut button.
struct CompactBarGeometry {
    let width: CGFloat
    let button: CGFloat
    let gap: CGFloat
    let inset: CGFloat
    let count: Int

    init(metrics: InterfaceMetrics, count: Int) {
        width = metrics.size.panelWidth
        button = metrics.size.barButtonHeight
        gap = metrics.spacing.xs
        inset = metrics.size.headerPadding
        self.count = count
    }

    var fieldWidth: CGFloat {
        guard count > 0 else { return width }
        return width - inset - CGFloat(count) * button - CGFloat(count - 1) * gap
    }
}

/// The compact bar's shortcuts: flat buttons at the bar's trailing end, drawn at rest.
struct CompactBar: View {
    let commands: [CommandID]
    let selection: CommandID?
    let onRun: (CommandID) -> Void
    @Environment(\.metrics) private var metrics

    var body: some View {
        let geometry = CompactBarGeometry(metrics: metrics, count: commands.count)
        HStack(spacing: geometry.gap) {
            ForEach(commands, id: \.self) { command in
                BarButton(
                    chrome: .rounded, isSelected: selection == command, isCompact: true
                ) {
                    onRun(command)
                } label: {
                    SymbolImage(
                        name: command.sfSymbol, size: metrics.scaled(Theme.Typography.headerIconSize),
                        monochrome: true
                    )
                    .environment(\.symbolVariants, .none)
                    .foregroundStyle(
                        selection == command ? Theme.Colors.textPrimary : Theme.Colors.textSecondary)
                    .frame(
                        width: metrics.scaled(Theme.Typography.headerIconSize),
                        height: metrics.scaled(Theme.Typography.headerIconSize))
                }
                .focusable(false)
                .help(command.name)
                .accessibilityLabel(command.name)
                .accessibilityAddTraits(selection == command ? [.isSelected] : [])
            }
        }
        .padding(.trailing, geometry.inset)
    }
}
