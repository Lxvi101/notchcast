import SwiftUI

struct SkillsSettingsView: View {
    @Environment(AppSettings.self) private var settings
    @State private var npxPath = ""
    @State private var defaultAgents = ""
    @State private var token = ""
    @State private var tokenStored = false
    @State private var tokenError: String?

    var body: some View {
        @Bindable var settings = settings
        return Form {
            FeatureCommandsSection(owner: .skills, anchor: .skillsCommands)

            Section {
                LabeledContent {
                    HStack(spacing: Theme.Spacing.md) {
                        TextField("", text: $npxPath, prompt: Text(verbatim: "/opt/homebrew/bin/npx"))
                            .labelsHidden()
                            .onSubmit(commitNpxPath)
                        Button("Choose…", action: chooseNpx)
                    }
                } label: {
                    SettingsRowTitle(.skillsCLI, "Custom npx Path")
                    Text("Leave empty to find npx automatically: Homebrew, nvm, fnm, Volta, mise and the like.")
                }
                Toggle(isOn: $settings.skillsDisablesTelemetry) {
                    SettingsRowTitle(.skillsCLI, "Disable Skills CLI Telemetry")
                    Text("Opts out of the anonymous usage data the Skills CLI collects. Notchcast collects none.")
                }
            } header: {
                SettingsSectionHeader(.skillsCLI)
            } footer: {
                Text("Installing, replacing and removing CLI-managed skills runs `npx skills`.")
            }

            Section {
                LabeledContent {
                    TextField("", text: $defaultAgents, prompt: Text(verbatim: "Claude Code, Codex"))
                        .labelsHidden()
                        .onSubmit(commitDefaultAgents)
                } label: {
                    SettingsRowTitle(.skillsInstalling, "Default Agents")
                    Text("Agents ticked when you install a skill, separated by commas, as the picker names them.")
                }
            } header: {
                SettingsSectionHeader(.skillsInstalling)
            }

            Section {
                LabeledContent {
                    HStack(spacing: Theme.Spacing.md) {
                        SecureField(
                            "", text: $token,
                            prompt: Text(tokenStored ? "Saved in the Keychain" : "Optional"))
                            .labelsHidden()
                            .onSubmit(saveToken)
                        Button("Save", action: saveToken)
                            .disabled(token.trimmingCharacters(in: .whitespaces).isEmpty)
                        Button("Remove", role: .destructive, action: removeToken)
                            .disabled(!tokenStored)
                    }
                } label: {
                    SettingsRowTitle(.skillsGitHub, "GitHub Personal Access Token")
                    Text("Raises GitHub’s limit for skill contents, stars and update checks from 60 to 5,000 requests an hour.")
                }
                if let tokenError {
                    Text(verbatim: tokenError).font(.caption).foregroundStyle(Theme.Colors.destructive)
                }
            } header: {
                SettingsSectionHeader(.skillsGitHub)
            }
        }
        .formStyle(.grouped)
        .settingsScrollTarget(.skills)
        .onAppear {
            npxPath = settings.skillsNpxPath
            defaultAgents = settings.skillsDefaultAgents.joined(separator: ", ")
            tokenStored = SkillsGitHubToken.isStored()
        }
        .onDisappear {
            commitNpxPath()
            commitDefaultAgents()
        }
    }

    private func commitNpxPath() {
        let trimmed = npxPath.trimmingCharacters(in: .whitespaces)
        if trimmed != settings.skillsNpxPath { settings.skillsNpxPath = trimmed }
    }

    private func commitDefaultAgents() {
        let agents = defaultAgents.split(separator: ",")
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty }
        if agents != settings.skillsDefaultAgents { settings.skillsDefaultAgents = agents }
    }

    private func chooseNpx() {
        guard
            let url = ExecutablePicker.choose(
                message: String(localized: "Choose the npx executable Skills should run."),
                startingAt: URL(fileURLWithPath: "/opt/homebrew/bin"))
        else { return }
        npxPath = url.path
        commitNpxPath()
    }

    private func saveToken() {
        do {
            try SkillsGitHubToken.store(token)
            token = ""
            tokenError = nil
        } catch {
            tokenError = String(localized: "The token couldn’t be saved to the Keychain.")
        }
        tokenStored = SkillsGitHubToken.isStored()
    }

    private func removeToken() {
        do {
            try SkillsGitHubToken.store("")
            tokenError = nil
        } catch {
            tokenError = String(localized: "The token couldn’t be removed from the Keychain.")
        }
        tokenStored = SkillsGitHubToken.isStored()
    }
}
