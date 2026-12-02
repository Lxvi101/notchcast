import Foundation

/// The last scan of listening sockets. It scans only when asked, never on a timer.
@MainActor
@Observable
final class PortSession {
    private(set) var processes: [ListeningProcess] = []
    /// False until the first scan lands, so an empty list can say "Scanning…" instead of "None".
    private(set) var hasScanned = false
    /// Called after every scan lands, for the menu bar item's open menu.
    @ObservationIgnored var onScan: (() -> Void)?
    @ObservationIgnored private var scan: Task<Void, Never>?
    @ObservationIgnored private var generation = 0

    /// A newer request supersedes an older one, so a slow scan can't overwrite a fresher list.
    func refresh() {
        generation += 1
        let requested = generation
        scan?.cancel()
        scan = Task { [weak self] in
            let processes = await Self.scanned()
            guard !Task.isCancelled, let self, requested == generation else { return }
            if self.processes != processes { self.processes = processes }
            hasScanned = true
            scan = nil
            onScan?()
        }
    }

    @concurrent
    private static func scanned() async -> [ListeningProcess] {
        PortScanner.scan()
    }
}
