import SwiftUI

struct MacTubeSettingsView: View {
    @Environment(AppSettings.self) private var settings
    @Environment(MainAppLink.self) private var mainApp

    var body: some View {
        @Bindable var settings = settings
        return Form {
            Section {
                Toggle(isOn: $settings.macTubeEnabled) {
                    SettingsFeatureToggleLabel(
                        anchor: .macTubeMacTube, title: "Enable Downloader",
                        subtitle: "Save videos, playlists and audio with yt-dlp.")
                }
            }
            .settingsAnchor(.macTubeMacTube)

            Section {
                LabeledContent {
                    if settings.macTubeOutputFolder != nil {
                        Button(
                            String(localized: "mactube-use-default-folder", defaultValue: "Use Default"),
                            action: { settings.macTubeOutputFolder = nil })
                    }
                    Button("Choose…") {
                        if let folder = MacTubeFolders.chooseOutputFolder(current: settings.macTubeOutputFolder) {
                            settings.macTubeOutputFolder = folder
                        }
                    }
                } label: {
                    SettingsRowTitle(.macTubeDownloads, "Save To")
                    Text(
                        (MacTubeFolders.outputFolder(chosen: settings.macTubeOutputFolder) as NSString)
                            .abbreviatingWithTildeInPath)
                }
                Picker(selection: $settings.macTubeQuality) {
                    ForEach(MacTubeQuality.allCases, id: \.self) { Text(verbatim: $0.title).tag($0) }
                } label: {
                    SettingsRowTitle(.macTubeDownloads, "Video Quality")
                    Text("Never above this; a lower one when it isn’t offered.")
                }
                Picker(selection: $settings.macTubeAudioFormat) {
                    ForEach(MacTubeAudioFormat.allCases, id: \.self) { Text(verbatim: $0.title).tag($0) }
                } label: {
                    SettingsRowTitle(.macTubeDownloads, "Audio Format")
                    Text("Original keeps the source without converting it.")
                }
                Picker(selection: $settings.macTubeConcurrency) {
                    ForEach(MacTubeQueuePolicy.concurrencyRange, id: \.self) { Text(verbatim: "\($0)").tag($0) }
                } label: {
                    SettingsRowTitle(.macTubeDownloads, "Downloads at Once")
                }
            } header: {
                SettingsSectionHeader(.macTubeDownloads)
            }
            .settingsEnabled(settings.macTubeEnabled)

            Section {
                Toggle(isOn: $settings.macTubeEmbedsMetadata) {
                    SettingsRowTitle(.macTubeProcessing, "Embed Metadata")
                    Text("Title, artist and chapters, written into the file.")
                }
                Toggle(isOn: $settings.macTubeEmbedsThumbnail) {
                    SettingsRowTitle(.macTubeProcessing, "Embed Thumbnail")
                }
                Toggle(isOn: $settings.macTubeRemovesSponsors) {
                    SettingsRowTitle(.macTubeProcessing, "Remove Sponsor Segments")
                    Text("Cuts sponsors, self-promotion and reminders, using SponsorBlock.")
                }
                Toggle(isOn: $settings.macTubeUsesChromeSignIn) {
                    SettingsRowTitle(.macTubeProcessing, "Use Chrome Sign-In")
                    Text("For videos that need an account. macOS asks before yt-dlp reads Chrome’s cookies.")
                }
            } header: {
                SettingsSectionHeader(.macTubeProcessing)
            } footer: {
                Text("Embedding and removing segments need ffmpeg.")
            }
            .settingsEnabled(settings.macTubeEnabled)

            MacTubeToolsSection(tools: mainApp.status.macTube) { mainApp.send(.macTube($0)) }

            FeatureCommandsSection(owner: .macTube, anchor: .macTubeCommands)
                .settingsEnabled(settings.macTubeEnabled)
        }
        .formStyle(.grouped)
        .settingsScrollTarget(.macTube)
        .onAppear {
            if mainApp.status.macTube.scannedAt == nil { mainApp.send(.macTube(.refreshTools)) }
        }
    }
}
