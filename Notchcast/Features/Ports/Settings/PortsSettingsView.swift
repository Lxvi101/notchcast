import SwiftUI

struct PortsSettingsView: View {
    @Environment(AppSettings.self) private var settings

    var body: some View {
        @Bindable var settings = settings
        return Form {
            FeatureCommandsSection(owner: .ports, anchor: .portsCommands)

            Section {
                Picker(selection: $settings.portKillSignal) {
                    ForEach(PortKillSignal.allCases) { signal in
                        Text(signal.title).tag(signal)
                    }
                } label: {
                    SettingsRowTitle(.portsOptions, "Kill Signal")
                    Text("SIGTERM lets a server shut down cleanly; SIGKILL can’t be ignored.")
                }
                Picker(selection: $settings.portPrimaryAction) {
                    ForEach(PortPrimaryAction.allCases) { action in
                        Text(action.title).tag(action)
                    }
                } label: {
                    SettingsRowTitle(.portsOptions, "Primary Action")
                    Text("What ↵ does in Open Ports.")
                }
                Toggle(isOn: $settings.portsShowInMenuBar) {
                    SettingsRowTitle(.portsOptions, "Show Open Ports in Menu Bar")
                    Text("Scans only when you open the menu.")
                }
            } header: {
                SettingsSectionHeader(.portsOptions)
            }
        }
        .formStyle(.grouped)
        .settingsScrollTarget(.ports)
    }
}
