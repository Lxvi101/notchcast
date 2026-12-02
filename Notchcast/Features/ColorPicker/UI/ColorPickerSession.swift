import Foundation

/// What Color Picker's screens are in the middle of; nothing here outlives a quit.
@MainActor
@Observable
final class ColorPickerSession {
    enum LibraryFilter: Equatable {
        case all
        case favorites
    }

    enum Extraction: Equatable {
        case idle
        case loading(URL)
        case loaded(URL, [DominantColors.Swatch])
        case failed(String)
    }

    enum Generation: Equatable {
        case idle
        case loading(String)
        case loaded(String, [ColorValue])
        case failed(String, String)

        var prompt: String? {
            switch self {
            case .idle: return nil
            case .loading(let prompt), .loaded(let prompt, _), .failed(let prompt, _): return prompt
            }
        }
    }

    var libraryFilter = LibraryFilter.all
    /// Organize Colors' multi-selection; ids whose colour has gone are pruned as it renders.
    var selected: Set<SavedColor.ID> = []
    var extraction = Extraction.idle
    var generation = Generation.idle
    /// The notation Convert Color last copied, which it lists first next time.
    var lastConvertedFormat: ColorFormat?
}
