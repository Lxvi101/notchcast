import SwiftUI

/// The action bar's leading slot: what the palette is showing, and the app menu behind it.
struct PaletteContextButton: View {
    let mode: PaletteMode
    let isOpen: Bool
    let action: () -> Void
    @Environment(\.metrics) private var metrics

    var body: some View {
        let command = mode.contextCommand
        BarButton(chrome: .rounded, isSelected: isOpen, isCompact: true, action: action) {
            HStack(spacing: metrics.spacing.sm) {
                Group {
                    if let command {
                        IconTile(symbol: command.sfSymbol, tint: command.tint)
                    } else {
                        Image(nsImage: NSApp.applicationIconImage).resizable()
                    }
                }
                .frame(width: metrics.size.contextIcon, height: metrics.size.contextIcon)
                Text(command?.name ?? Bundle.main.appDisplayName)
                    .font(metrics.typography.bar)
                    .foregroundStyle(Theme.Colors.textSecondary)
                    .lineLimit(1)
            }
        }
        .accessibilityElement(children: .combine)
    }
}

private extension PaletteMode {
    /// The command whose name a screen goes by; nil falls back to the app's own name and icon.
    var contextCommand: CommandID? {
        switch self {
        case .launcher, .uninstall, .meetingDetails, .extensionCommand: nil
        case .clipboard: .clipboardHistory
        case .ai, .aiHistory: .quickAI
        case .calculatorHistory: .calculatorHistory
        case .emoji: .searchEmoji
        case .fileSearch: .searchFiles
        case .pinnedFolders: .pinnedFolders
        case .menuSearch: .searchMenuItems
        case .switchWindows: .switchWindows
        case .rooms: .switchRoom
        case .roomWindows: .createRoom
        case .schedule: .mySchedule
        case .eventEditor: .createEvent
        case .customCommandEditor: .createCustomCommand
        case .customCommands: .searchCustomCommands
        case .quicklinks: .searchQuicklinks
        case .quicklinkEditor: .createQuicklink
        case .snippets: .searchSnippets
        case .snippetEditor: .createSnippet
        case .dictionary: .define
        case .openPorts: .openPorts
        case .namedPorts: .namedPorts
        case .caffeinateFor: .caffeinateFor
        case .caffeinateUntil: .caffeinateUntil
        case .caffeinateWhile: .caffeinateWhile
        case .caffeinationSchedules: .scheduleCaffeination
        case .colors: .organizeColors
        case .convertColor: .convertColor
        case .colorNames: .colorNames
        case .extractedColors: .extractColors
        case .generateColors: .generateColors
        case .macTube, .macTubePlaylist: .downloadVideo
        case .macTubeDownloads: .macTubeDownloads
        case .skillSearch, .skillDetail, .skillInstall: .searchSkills
        case .installedSkills: .manageSkills
        case .agentPlugins: .managePlugins
        case .agentPackage: .inspectAgentPackage
        }
    }
}
