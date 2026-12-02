import Foundation

/// A finished download, kept so it can be found and revealed long after the queue forgot it.
struct MacTubeHistoryItem: Codable, Sendable, Equatable, Identifiable {
    let id: UUID
    let video: MacTubeVideo
    let request: MacTubeRequest
    let outputPath: String
    let completedAt: Date
}
