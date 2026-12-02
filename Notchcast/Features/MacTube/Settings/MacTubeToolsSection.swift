import SwiftUI

/// yt-dlp, ffmpeg and the JavaScript runtime as the main app found them, with what fixes each.
struct MacTubeToolsSection: View {
    @Environment(AppSettings.self) private var settings
    let tools: MacTubeTools
    let send: (MacTubeSettingsRequest) -> Void

    private static let ffmpegInstall = "brew install ffmpeg"

    private var isBusy: Bool { tools.activity != .idle }

    var body: some View {
        Section {
            LabeledContent {
                if isBusy {
                    ProgressView().controlSize(.small)
                } else if !tools.hasYtDlp {
                    Button("Install") { send(.installYtDlp) }
                } else if tools.ytDlpIsManaged {
                    Button("Update") { send(.updateYtDlp) }
                }
                chooseButtons(for: \.macTubeYtDlpPath, named: "yt-dlp")
            } label: {
                SettingsRowTitle(.macTubeTools, "yt-dlp")
                Text(ytDlpStatus)
            }
            LabeledContent {
                chooseButtons(for: \.macTubeFFmpegPath, named: "ffmpeg")
            } label: {
                SettingsRowTitle(.macTubeTools, "ffmpeg")
                Text(ffmpegStatus)
            }
            if tools.scannedAt != nil, !tools.hasFFmpeg, tools.brewPath != nil {
                LabeledContent {
                    Button("Copy") { _ = Paster.copyPlainText(Self.ffmpegInstall) }
                } label: {
                    Text("Install ffmpeg with Homebrew")
                    Text(verbatim: Self.ffmpegInstall).monospaced()
                }
            }
            LabeledContent {
                Button("Check Again") { send(.refreshTools) }
                    .disabled(isBusy)
            } label: {
                SettingsRowTitle(.macTubeTools, "JavaScript Runtime")
                Text(runtimeStatus)
            }
        } header: {
            SettingsSectionHeader(.macTubeTools)
        } footer: {
            if let problem = tools.problem { Text(problem).foregroundStyle(.red) }
        }
        .settingsEnabled(settings.macTubeEnabled)
    }

    @ViewBuilder
    private func chooseButtons(for path: ReferenceWritableKeyPath<AppSettings, String?>, named name: String)
        -> some View
    {
        if settings[keyPath: path] != nil {
            Button(String(localized: "mactube-use-automatic-tool", defaultValue: "Use Automatic")) {
                settings[keyPath: path] = nil
            }
        }
        Button("Choose…") {
            if let chosen = MacTubeFolders.chooseTool(named: name) { settings[keyPath: path] = chosen }
        }
    }

    private var ytDlpStatus: String {
        switch tools.activity {
        case .installing: return String(localized: "Installing…")
        case .updating: return String(localized: "Updating…")
        case .scanning where tools.scannedAt == nil: return String(localized: "Looking…")
        default: break
        }
        guard let path = tools.ytDlpPath else { return String(localized: "Not installed") }
        let version = tools.ytDlpVersion ?? ""
        if tools.ytDlpIsManaged { return String(localized: "\(version), installed by Notchcast and kept up to date") }
        return "\(version) · \((path as NSString).abbreviatingWithTildeInPath)"
    }

    private var ffmpegStatus: String {
        guard let path = tools.ffmpegPath else {
            guard tools.scannedAt != nil else { return String(localized: "Looking…") }
            return String(localized: "Not found: videos save as single files, and audio as the original.")
        }
        return "\(tools.ffmpegVersion ?? "") · \((path as NSString).abbreviatingWithTildeInPath)"
    }

    private var runtimeStatus: String {
        guard let path = tools.jsRuntimePath else {
            guard tools.scannedAt != nil else { return String(localized: "Looking…") }
            return String(localized: "None found, so YouTube may offer fewer formats. Deno or Node fixes this.")
        }
        return (path as NSString).abbreviatingWithTildeInPath
    }
}
