import SwiftUI

struct PinnedFoldersSettingsView: View {
    @Environment(AppSettings.self) private var settings
    /// Recomputed only on change: a `fileExists` per row is too much per body render.
    @State private var missing: Set<String> = []

    private let homeDirectory = FileManager.default.homeDirectoryForCurrentUser

    var body: some View {
        Form {
            Section {
                ForEach(settings.pinnedFolders.folders) { folder in
                    PinnedFolderSettingsRow(
                        folder: folder, path: folder.expandedPath(homeDirectory: homeDirectory),
                        isMissing: missing.contains(folder.path),
                        canMoveUp: settings.pinnedFolders.canMove(folder.id, up: true),
                        canMoveDown: settings.pinnedFolders.canMove(folder.id, up: false),
                        onRename: { name, systemName in
                            settings.pinnedFolders.rename(folder.id, to: name, systemName: systemName)
                        },
                        onMove: { up in settings.pinnedFolders.move(folder.id, up: up) },
                        onRemove: { settings.pinnedFolders.remove(folder.id) })
                }
                HStack(spacing: Theme.Spacing.lg) {
                    Button("Pin Folder…") {
                        settings.pinnedFolders.add(
                            absolutePaths: PinnedFolderCoordinator.chooseFolders().map(\.path),
                            homeDirectory: homeDirectory)
                    }
                    if settings.pinnedFolders != .starter {
                        Button("Restore Defaults") { settings.pinnedFolders = .starter }
                    }
                }
            } header: {
                SettingsSectionHeader(.pinnedFoldersFolders)
            } footer: {
                Text("In Pinned Folders, ⌘1…⌘0 open the first ten folders, and ⌘↵ shows one in Finder.")
                    .foregroundStyle(.secondary)
            }

            FeatureCommandsSection(owner: .pinnedFolders, anchor: .pinnedFoldersCommands)
        }
        .formStyle(.grouped)
        .settingsScrollTarget(.pinnedFolders)
        .onAppear(perform: refreshMissing)
        .onChange(of: settings.pinnedFolders) { _, _ in refreshMissing() }
    }

    private func refreshMissing() {
        missing = Set(
            settings.pinnedFolders.folders.filter { folder in
                var isDirectory: ObjCBool = false
                let path = folder.expandedPath(homeDirectory: homeDirectory)
                return !FileManager.default.fileExists(atPath: path, isDirectory: &isDirectory)
                    || !isDirectory.boolValue
            }.map(\.path))
    }
}

private struct PinnedFolderSettingsRow: View {
    let folder: PinnedFolder
    let path: String
    let isMissing: Bool
    let canMoveUp: Bool
    let canMoveDown: Bool
    let onRename: (_ name: String, _ systemName: String) -> Void
    let onMove: (_ up: Bool) -> Void
    let onRemove: () -> Void

    @State private var name = ""

    private var systemName: String { FileManager.default.displayName(atPath: path) }

    var body: some View {
        LabeledContent {
            HStack(spacing: Theme.Spacing.sm) {
                if isMissing {
                    Image(systemName: "exclamationmark.triangle.fill")
                        .foregroundStyle(.orange)
                        .help("This folder no longer exists.")
                }
                Button { onMove(true) } label: { Image(systemName: "chevron.up") }
                    .buttonStyle(.borderless)
                    .disabled(!canMoveUp)
                    .accessibilityLabel("Move Up")
                Button { onMove(false) } label: { Image(systemName: "chevron.down") }
                    .buttonStyle(.borderless)
                    .disabled(!canMoveDown)
                    .accessibilityLabel("Move Down")
                Button(action: onRemove) {
                    Image(systemName: "xmark.circle.fill")
                        .foregroundStyle(.tertiary)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Unpin \(systemName)")
            }
        } label: {
            HStack {
                Image(nsImage: IconCache.icon(forFile: path))
                    .resizable()
                    .renderingMode(.original)
                    .interpolation(.high)
                    .id(IconCache.style.generation)
                    .frame(width: SettingsListMetrics.iconSize, height: SettingsListMetrics.iconSize)
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 1) {
                    TextField("Name", text: $name, prompt: Text(systemName))
                        .labelsHidden()
                        .textFieldStyle(.plain)
                    Text(folder.path)
                        .font(.caption)
                        .foregroundStyle(isMissing ? AnyShapeStyle(.tertiary) : AnyShapeStyle(.secondary))
                        .lineLimit(1)
                        .truncationMode(.middle)
                }
            }
        }
        .onAppear { name = folder.customName ?? "" }
        .onChange(of: folder.customName) { _, new in name = new ?? "" }
        .onChange(of: name) { _, new in onRename(new, systemName) }
    }
}
