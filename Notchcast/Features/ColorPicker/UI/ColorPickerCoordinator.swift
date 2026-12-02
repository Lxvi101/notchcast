import AppKit

/// Color Picker's action surface: pick, copy, convert, name, extract, generate and organise.
@MainActor
final class ColorPickerCoordinator {
    private let settings: AppSettings
    private let appIndex: AppIndex
    private let paletteCoordinator: PaletteCoordinator
    private unowned let core: AppCore

    let session = ColorPickerSession()
    /// Read on first use, so a launch that never touches a colour never reads the file.
    private(set) lazy var store = ColorHistoryStore()
    /// Parsed on first use: about two thousand names with their Oklab coordinates.
    private(set) lazy var names = ColorNameTable.bundled()

    private var menuBarController: ColorPickerMenuBarController?
    private lazy var wheel = ColorWheelController { [weak self] color in self?.picked(color) }
    private var isPicking = false
    private var extractionTask: Task<Void, Never>?
    private var generationTask: Task<Void, Never>?

    /// Long enough for the palette's fade to leave the screen before the loupe reads it.
    private static let paletteFadeDelay = Duration.milliseconds(220)

    init(
        settings: AppSettings, appIndex: AppIndex, paletteCoordinator: PaletteCoordinator,
        core: AppCore
    ) {
        self.settings = settings
        self.appIndex = appIndex
        self.paletteCoordinator = paletteCoordinator
        self.core = core
    }

    // MARK: - Formats

    /// The copy-format preference, as it applies to this colour.
    func format(for color: ColorValue) -> ColorFormat {
        settings.colorPickerFormat.keepingAlpha(of: color)
    }

    func formatted(_ color: ColorValue) -> String {
        format(for: color).string(for: color)
    }

    /// Convert Color's rows: every notation Color Picker writes, last used first.
    func convertFormats(for color: ColorValue) -> [ColorFormat] {
        var formats = ColorFormat.pickerFormats.map { $0.keepingAlpha(of: color) }
        if let last = session.lastConvertedFormat, let index = formats.firstIndex(of: last) {
            formats.insert(formats.remove(at: index), at: 0)
        }
        return formats
    }

    // MARK: - Presence

    func applyMenuBarItem() {
        let shows = settings.colorPickerShowsInMenuBar
        guard shows != (menuBarController != nil) else { return }
        menuBarController?.remove()
        menuBarController = shows ? ColorPickerMenuBarController(coordinator: self) : nil
    }

    /// Generate Colors asks the AI feature's default model, so it exists only while AI is on.
    func applyAIPresence() {
        appIndex.setCommandsVisible([.generateColors], settings.aiEnabled)
        if !settings.aiEnabled { cancelGeneration() }
    }

    // MARK: - Commands

    /// Hides the palette first: the loupe would otherwise pick the palette itself.
    func pickColor(returningTo mode: PaletteMode? = nil) async {
        guard !isPicking else { return }
        isPicking = true
        defer { isPicking = false }
        if paletteCoordinator.isVisible {
            paletteCoordinator.hidePalette(restoreFocus: true)
            try? await Task.sleep(for: Self.paletteFadeDelay)
        }
        guard let color = await ColorSamplerService.sample() else { return }
        picked(color)
        if let mode { paletteCoordinator.showPalette(mode: mode) }
    }

    func showLibrary(_ filter: ColorPickerSession.LibraryFilter) {
        if session.libraryFilter != filter { session.selected = [] }
        session.libraryFilter = filter
        paletteCoordinator.togglePalette(mode: .colors)
    }

    func showConvert(text: String? = nil) {
        paletteCoordinator.togglePalette(mode: .convertColor, seeding: text)
    }

    func showNames(text: String? = nil) {
        paletteCoordinator.togglePalette(mode: .colorNames, seeding: text)
    }

    /// Opens on whatever image Finder has selected; a later open re-reads the selection.
    func extractFromFinderSelection() {
        extractionTask?.cancel()
        do {
            let url = try ImageColorScanner.selectedImage()
            session.extraction = .loading(url)
            extractionTask = Task { [weak self] in
                let result: ColorPickerSession.Extraction
                do {
                    let swatches = try await ImageColorScanner.dominantColors(at: url)
                    result = .loaded(url, swatches)
                } catch is CancellationError {
                    return
                } catch {
                    result = .failed(error.localizedDescription)
                }
                guard let self, !Task.isCancelled, session.extraction == .loading(url) else { return }
                session.extraction = result
            }
        } catch {
            session.extraction = .failed(error.localizedDescription)
        }
        paletteCoordinator.showPalette(mode: .extractedColors)
    }

    func showWheel(startingAt color: ColorValue? = nil) {
        paletteCoordinator.hidePalette(restoreFocus: false)
        wheel.show(startingAt: color ?? store.history.items.first?.color)
    }

    /// A carried description is only typed in: a model is asked when the reader presses ↵.
    func showGenerate(prompt: String? = nil) {
        paletteCoordinator.togglePalette(mode: .generateColors, seeding: prompt)
    }

    func generate(prompt: String) {
        let trimmed = prompt.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, session.generation != .loading(trimmed) else { return }
        generationTask?.cancel()
        session.generation = .loading(trimmed)
        generationTask = Task { [weak self] in
            guard let self else { return }
            let outcome: ColorPickerSession.Generation
            do {
                let colors = try await requestPalette(for: trimmed)
                outcome =
                    colors.isEmpty
                    ? .failed(trimmed, String(localized: "No colors came back for that description."))
                    : .loaded(trimmed, colors)
            } catch is CancellationError {
                return
            } catch {
                outcome = .failed(trimmed, error.localizedDescription)
            }
            guard !Task.isCancelled, session.generation == .loading(trimmed) else { return }
            session.generation = outcome
        }
    }

    func cancelGeneration() {
        generationTask?.cancel()
        generationTask = nil
        if case .loading = session.generation { session.generation = .idle }
    }

    func openSettings() {
        paletteCoordinator.hidePalette(restoreFocus: false)
        core.settingsCoordinator.showSettings(tab: .colorPicker)
    }

    // MARK: - Copying

    /// Unmarked, so the copy enters clipboard history like any colour the reader meant to keep.
    func copy(_ color: ColorValue, as format: ColorFormat? = nil, recording: Bool = true) {
        let text = (format ?? self.format(for: color)).string(for: color)
        paletteCoordinator.hidePalette(restoreFocus: false)
        Paster.copyPlainText(text)
        if recording { store.record(color) }
        report(String(localized: "Copied \(text)"))
    }

    func paste(_ color: ColorValue, as format: ColorFormat? = nil) {
        let text = (format ?? self.format(for: color)).string(for: color)
        let target = paletteCoordinator.targetApp
        paletteCoordinator.hidePalette(restoreFocus: false)
        store.record(color)
        Paster.pasteString(text, previousApp: target)
    }

    func copyConverted(_ color: ColorValue, as format: ColorFormat) {
        session.lastConvertedFormat = format
        copy(color, as: format)
    }

    func copyText(_ text: String) {
        paletteCoordinator.hidePalette(restoreFocus: false)
        Paster.copyPlainText(text)
        report(String(localized: "Copied \(text)"))
    }

    func copy(_ colors: [ColorValue], as export: ColorExport, recording: Bool) {
        guard !colors.isEmpty else { return }
        paletteCoordinator.hidePalette(restoreFocus: false)
        Paster.copyPlainText(export.text(for: colors, spelledAs: formatted))
        if recording { store.record(colors) }
        report(String(localized: "Copied \(colors.count) colors"))
    }

    var pasteTargetName: String? { paletteCoordinator.targetApp?.localizedName }

    func report(_ message: String) {
        core.showMessage(message)
    }

    // MARK: - Organizing

    func toggleFavorite(_ ids: Set<SavedColor.ID>) {
        let items = store.history.items.filter { ids.contains($0.id) }
        let favorite = !items.allSatisfy(\.isFavorite)
        store.setFavorite(favorite, for: ids)
        report(
            favorite
                ? String(localized: "Added to Favorites") : String(localized: "Removed from Favorites"))
    }

    func moveFavorite(_ id: SavedColor.ID, up: Bool) {
        store.moveFavorite(id, up: up)
    }

    func editTitle(_ saved: SavedColor) async {
        guard
            let title = await core.askText(
                title: String(localized: "Edit Title"), message: formatted(saved.color),
                placeholder: String(localized: "Brand Color"), text: saved.title ?? "",
                confirmTitle: String(localized: "Save"))
        else { return }
        store.setTitle(title, for: saved.id)
    }

    func moveToGroup(_ ids: Set<SavedColor.ID>, group: String) {
        store.setGroup(group, for: ids)
        report(String(localized: "Moved to \(ColorGroups.display(ColorGroups.normalize(group)))"))
    }

    func moveToNewGroup(_ ids: Set<SavedColor.ID>) async {
        guard
            let name = await core.askText(
                title: String(localized: "New Group"),
                message: String(localized: "Use a slash to nest groups, as in Work/Calendar."),
                placeholder: String(localized: "Group Name"),
                confirmTitle: String(localized: "Move to Group")),
            !ColorGroups.normalize(name).isEmpty
        else { return }
        moveToGroup(ids, group: name)
    }

    func removeFromGroup(_ ids: Set<SavedColor.ID>) {
        store.setGroup(nil, for: ids)
        report(String(localized: "Removed from group"))
    }

    func renameGroup(_ group: String) async {
        guard
            let entered = await core.askText(
                title: String(localized: "Rename Group"), message: nil,
                placeholder: String(localized: "Group Name"), text: group,
                confirmTitle: String(localized: "Rename"))
        else { return }
        let name = ColorGroups.normalize(entered)
        guard !name.isEmpty, name != group else { return }
        guard !ColorGroups.isRenameTaken(store.history.groups, from: group, to: name) else {
            report(String(localized: "A group with this name already exists"), tone: .danger)
            return
        }
        store.renameGroup(group, to: name)
    }

    func deleteGroup(_ group: String) async {
        let nested = store.history.groups.contains { $0.hasPrefix(group + "/") }
        let name = ColorGroups.display(group)
        let message =
            nested
            ? String(localized: """
                \(name) and the groups inside it are deleted. The colors stay in your history.
                """)
            : String(localized: "\(name) is deleted. The colors stay in your history.")
        guard
            await core.confirm(
                title: String(localized: "Delete Group?"), message: message,
                symbol: "folder.badge.minus",
                confirmTitle: String(localized: "Delete Group"))
        else { return }
        store.deleteGroup(group)
    }

    func delete(_ ids: Set<SavedColor.ID>) async {
        guard !ids.isEmpty else { return }
        let message =
            ids.count == 1
            ? String(localized: "The color is removed from your history.")
            : String(localized: "\(ids.count) colors are removed from your history.")
        guard
            await core.confirm(
                title: ids.count == 1
                    ? String(localized: "Delete Color?") : String(localized: "Delete Colors?"),
                message: message, symbol: "trash", confirmTitle: String(localized: "Delete"))
        else { return }
        store.remove(ids)
        session.selected.subtract(ids)
    }

    func deleteAll() async {
        guard
            await core.confirm(
                title: String(localized: "Delete All Colors?"),
                message: String(localized: "Every saved color goes, favorites and groups included."),
                symbol: "trash", confirmTitle: String(localized: "Delete All"))
        else { return }
        store.removeAll()
        session.selected = []
    }

    // MARK: - Private

    private func picked(_ color: ColorValue) {
        store.record(color)
        let text = formatted(color)
        Paster.copyPlainText(text)
        if settings.colorPickerShowsColorName, let name = names.name(for: color) {
            report(String(localized: "Copied \(text) (\(name))"))
        } else {
            report(String(localized: "Copied \(text)"))
        }
    }

    private func report(_ message: String, tone: DialogTone) {
        core.showMessage(message, tone: tone)
    }

    private func requestPalette(for prompt: String) async throws -> [ColorValue] {
        guard let selection = core.aiSettings.defaultModel else {
            throw AIProviderError.unavailable(
                String(localized: "Choose a default AI model in Settings."))
        }
        let provider = try AIProviderFactory.make(
            selection: selection, settings: core.aiSettings, subscription: core.chatGPTSubscription,
            installedAI: core.installedAI)
        let request = AIRequest(
            instructions: ColorPalettePrompt.instructions,
            messages: [AIMessage(role: .user, text: ColorPalettePrompt.message(for: prompt))],
            maxOutputTokens: provider is AppleIntelligenceProvider ? 512 : 4096)
        var reply = ""
        for try await event in provider.stream(request) {
            guard case .text(let delta) = event else { continue }
            reply += delta
        }
        try Task.checkCancellation()
        return ColorPalettePrompt.colors(in: reply)
    }
}
