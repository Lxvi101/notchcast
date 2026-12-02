import Foundation

/// The feature's file: the queue as it stood, the history, and when the tools were last updated.
struct MacTubeLibrary: Codable, Sendable, Equatable {
    var jobs: [MacTubeJob] = []
    var history: [MacTubeHistoryItem] = []
    var lastToolUpdateCheck: Date?

    /// A damaged file starts the library empty rather than refusing to load the feature.
    static func decode(_ data: Data?) -> MacTubeLibrary {
        guard let data, let library = try? JSONDecoder().decode(MacTubeLibrary.self, from: data) else {
            return MacTubeLibrary()
        }
        return library
    }

    func encoded() throws -> Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        return try encoder.encode(self)
    }
}
