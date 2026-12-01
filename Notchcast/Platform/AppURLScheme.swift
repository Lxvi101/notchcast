import Foundation

/// This channel's own link scheme: `notchcast`, or `notchcast-dev` for Debug. Set in project.yml.
enum AppURLScheme {
    static let current: String = {
        guard let scheme = Bundle.main.object(forInfoDictionaryKey: "NotchcastURLScheme") as? String
        else { preconditionFailure("Info.plist must name NotchcastURLScheme") }
        return scheme
    }()
}
