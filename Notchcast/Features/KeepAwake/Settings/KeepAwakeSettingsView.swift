import SwiftUI

struct KeepAwakeSettingsView: View {
    @Environment(AppSettings.self) private var settings

    var body: some View {
        @Bindable var settings = settings
        return Form {
            FeatureCommandsSection(owner: .keepAwake, anchor: .keepAwakeCommands)

            Section {
                Toggle(isOn: $settings.keepAwakePreventsDisplaySleep) {
                    SettingsRowTitle(.keepAwakeWhileCaffeinated, "Prevent display sleep")
                }
                Toggle(isOn: $settings.keepAwakeAllowsScreenSaver) {
                    SettingsRowTitle(.keepAwakeWhileCaffeinated, "Allow screen saver")
                    Text("Starts after the delay set in Lock Screen settings, with the display kept on.")
                }
                .settingsEnabled(settings.keepAwakePreventsDisplaySleep)
                Toggle(isOn: $settings.keepAwakePreventsSystemSleep) {
                    SettingsRowTitle(.keepAwakeWhileCaffeinated, "Prevent system sleep")
                }
                Toggle(isOn: $settings.keepAwakePreventsDiskSleep) {
                    SettingsRowTitle(.keepAwakeWhileCaffeinated, "Prevent disk sleep")
                }
                Toggle(isOn: $settings.keepAwakePreventsSleepOnAC) {
                    SettingsRowTitle(.keepAwakeWhileCaffeinated, "Prevent sleep on power adapter")
                    Text("Stays awake with the lid closed, while plugged in.")
                }
            } header: {
                SettingsSectionHeader(.keepAwakeWhileCaffeinated)
            }

            Section {
                Picker(selection: $settings.keepAwakeMenuBar) {
                    ForEach(KeepAwakeMenuBarVisibility.allCases) { visibility in
                        Text(visibility.title).tag(visibility)
                    }
                } label: {
                    SettingsRowTitle(.keepAwakeMenuBar, "Show in Menu Bar")
                }
                Picker(selection: $settings.keepAwakeMenuBarIcon) {
                    ForEach(KeepAwakeMenuBarIcon.allCases) { icon in
                        Label(icon.title, systemImage: icon.symbol(isActive: true)).tag(icon)
                    }
                } label: {
                    SettingsRowTitle(.keepAwakeMenuBar, "Menu Bar Icon")
                }
                .settingsEnabled(settings.keepAwakeMenuBar != .never)
            } header: {
                SettingsSectionHeader(.keepAwakeMenuBar)
            }

            Section {
                Toggle(isOn: $settings.keepAwakeStartsOnLaunch) {
                    SettingsRowTitle(.keepAwakeBehavior, "Caffeinate when Notchcast opens")
                    Text("Until you decaffeinate, unless a schedule is already running.")
                }
                Toggle(isOn: $settings.keepAwakeStopPausesSchedules) {
                    SettingsRowTitle(.keepAwakeBehavior, "Decaffeinate pauses a running schedule")
                    Text("Otherwise a running schedule has to be paused first.")
                }
            } header: {
                SettingsSectionHeader(.keepAwakeBehavior)
            }
        }
        .formStyle(.grouped)
        .settingsScrollTarget(.keepAwake)
    }
}

extension AppSettings {
    /// The session's power assertions, as the While Caffeinated boxes choose them.
    var keepAwakeOptions: KeepAwakeOptions {
        KeepAwakeOptions(
            preventsDisplaySleep: keepAwakePreventsDisplaySleep,
            preventsSystemSleep: keepAwakePreventsSystemSleep,
            preventsDiskSleep: keepAwakePreventsDiskSleep,
            preventsSleepOnAC: keepAwakePreventsSleepOnAC,
            allowsScreenSaver: keepAwakeAllowsScreenSaver)
    }
}
