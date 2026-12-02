import SwiftUI

struct ColorPickerSettingsView: View {
    @Environment(AppSettings.self) private var settings

    /// The example each format is shown with, the colour the notations were first written for.
    private static let sample = ColorValue(red: 1, green: 99 / 255, blue: 99 / 255)

    var body: some View {
        @Bindable var settings = settings
        return Form {
            FeatureCommandsSection(owner: .colorPicker, anchor: .colorPickerCommands)

            Section {
                Picker(selection: $settings.colorPickerFormat) {
                    ForEach(ColorFormat.pickerFormats, id: \.self) { format in
                        Text(verbatim: "\(format.title) — \(format.string(for: Self.sample))")
                            .tag(format)
                    }
                } label: {
                    SettingsRowTitle(.colorPickerOptions, "Color Format")
                    Text("How a picked or copied color is written.")
                }
                Toggle(isOn: $settings.colorPickerShowsColorName) {
                    SettingsRowTitle(.colorPickerOptions, "Show Color Name After Picking")
                    Text("The confirmation names the closest color.")
                }
                Toggle(isOn: $settings.colorPickerShowsInMenuBar) {
                    SettingsRowTitle(.colorPickerOptions, "Show in Menu Bar")
                    Text("Pick a color, or copy a favorite or recent one, from the menu bar.")
                }
            } header: {
                SettingsSectionHeader(.colorPickerOptions)
            }
        }
        .formStyle(.grouped)
        .settingsScrollTarget(.colorPicker)
    }
}
