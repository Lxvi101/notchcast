import Foundation

/// Which signal Kill sends; `ask` puts the choice in front of every kill.
enum PortKillSignal: String, CaseIterable, Identifiable, Sendable {
    case ask
    case terminate
    case kill

    var id: String { rawValue }

    /// Nil while the choice is still to be asked.
    var signal: Int32? {
        switch self {
        case .ask: nil
        case .terminate: SIGTERM
        case .kill: SIGKILL
        }
    }

    var title: String {
        switch self {
        case .ask: String(localized: "Ask Each Time")
        case .terminate: String(localized: "Terminate (SIGTERM)")
        case .kill: String(localized: "Force Kill (SIGKILL)")
        }
    }
}

/// What ↵ does on an open port; the others stay one chord or one ⌘K row away.
enum PortPrimaryAction: String, CaseIterable, Identifiable, Sendable {
    case kill
    case openInBrowser
    case copyURL
    case copyPort
    case showInFinder

    var id: String { rawValue }

    var title: String {
        switch self {
        case .kill: String(localized: "Kill Process")
        case .openInBrowser: String(localized: "Open in Browser")
        case .copyURL: String(localized: "Copy URL")
        case .copyPort: String(localized: "Copy Port")
        case .showInFinder: String(localized: "Show in Finder")
        }
    }
}
