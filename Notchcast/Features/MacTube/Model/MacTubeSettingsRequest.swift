import Foundation

/// What the MacTube pane asks of the main app, which alone installs and runs the tools.
enum MacTubeSettingsRequest: Codable, Sendable {
    case refreshTools
    case installYtDlp
    case updateYtDlp
}
