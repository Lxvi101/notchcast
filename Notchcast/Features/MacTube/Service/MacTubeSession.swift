import Foundation

/// The download screens' transient state: the link being read, and which playlist items are picked.
@MainActor
@Observable
final class MacTubeSession {
    enum Lookup: Equatable {
        case reading(URL)
        case found(URL, MacTubeLink)
        case failed(URL, MacTubeFailure)

        var url: URL {
            switch self {
            case .reading(let url), .found(let url, _), .failed(let url, _): url
            }
        }
    }

    /// Which half of a download the command asked for; the screen leads with it.
    var kind = MacTubeMediaKind.video
    private(set) var lookup: Lookup?
    /// Whether the current lookup read Chrome's cookies, so its retry knows not to offer them again.
    private(set) var usesChromeSignIn = false
    /// Picked playlist items, by id; a fresh playlist starts with every item picked.
    var picked: Set<String> = []

    var link: MacTubeLink? {
        guard case .found(_, let link) = lookup else { return nil }
        return link
    }

    func begin(_ url: URL, chromeSignIn: Bool) {
        usesChromeSignIn = chromeSignIn
        lookup = .reading(url)
    }

    /// Applied only while it still answers the link on screen; a newer lookup has replaced it.
    func finish(_ url: URL, with result: Result<MacTubeLink, MacTubeFailure>) {
        guard lookup == .reading(url) else { return }
        switch result {
        case .success(let link):
            lookup = .found(url, link)
            picked = Set(link.videos.map(\.id))
        case .failure(let failure):
            lookup = .failed(url, failure)
        }
    }

    func clear() {
        lookup = nil
        usesChromeSignIn = false
        picked = []
    }

    func togglePicked(_ id: String) {
        if picked.contains(id) { picked.remove(id) } else { picked.insert(id) }
    }
}
