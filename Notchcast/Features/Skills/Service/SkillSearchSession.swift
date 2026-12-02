import Foundation

/// The registry search as typed: debounced, and a newer query always cancels the older request.
@MainActor
@Observable
final class SkillSearchSession {
    enum Phase: Equatable {
        case idle
        case searching
        case loaded
        case failed(String)
    }

    private(set) var query = ""
    private(set) var results: [RegistrySkill] = []
    private(set) var phase = Phase.idle
    /// Nil shows every owner; one that leaves the results falls back to all.
    var ownerFilter: String?

    @ObservationIgnored private var task: Task<Void, Never>?
    private static let debounce = Duration.milliseconds(300)

    var visibleResults: [RegistrySkill] {
        guard let ownerFilter else { return results }
        return results.filter { $0.owner == ownerFilter }
    }

    var owners: [(owner: String, count: Int)] { SkillRegistry.ownerCounts(results) }

    func search(_ text: String) {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed != query || phase == .idle || isFailed else { return }
        query = trimmed
        task?.cancel()
        guard trimmed.count >= SkillRegistry.minimumQueryLength else {
            results = []
            phase = .idle
            return
        }
        phase = .searching
        task = Task { [weak self] in
            try? await Task.sleep(for: Self.debounce)
            guard !Task.isCancelled else { return }
            await self?.run(trimmed)
        }
    }

    func retry() {
        let current = query
        query = ""
        search(current)
    }

    func reset() {
        task?.cancel()
        task = nil
        query = ""
        results = []
        phase = .idle
        ownerFilter = nil
    }

    private var isFailed: Bool {
        if case .failed = phase { return true }
        return false
    }

    private func run(_ text: String) async {
        do {
            let found = try await SkillsRegistryClient.search(text)
            guard !Task.isCancelled, text == query else { return }
            results = found
            phase = .loaded
            if let ownerFilter, !found.contains(where: { $0.owner == ownerFilter }) { self.ownerFilter = nil }
        } catch is CancellationError {
            return
        } catch {
            guard !Task.isCancelled, text == query else { return }
            results = []
            let message = (error as? SkillsRegistryClient.Failure)?.message ?? error.localizedDescription
            phase = .failed(message)
        }
    }
}
