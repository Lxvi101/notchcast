import AppKit
import CoreGraphics

/// The reads behind starting the screen saver while the display is held on, and the start itself.
@MainActor
enum ScreenSaverLauncher {
    private static let engineBundleID = "com.apple.ScreenSaver.Engine"
    private static let engineURL = URL(fileURLWithPath: "/System/Library/CoreServices/ScreenSaverEngine.app")
    /// loginwindow's own fallback when Lock Screen's delay was never set.
    private static let defaultDelay = 1200

    /// System Settings › Lock Screen's "Start Screen Saver when inactive", in seconds; 0 is Never.
    static func delay() -> Int {
        let value = CFPreferencesCopyAppValue("idleTime" as CFString, "com.apple.screensaver" as CFString)
        return (value as? NSNumber)?.intValue ?? defaultDelay
    }

    /// loginwindow's own idle clock: any input, across the whole session.
    static func idleSeconds() -> TimeInterval {
        let anyInput = CGEventType(rawValue: UInt32.max) ?? .null
        return CGEventSource.secondsSinceLastEventType(.combinedSessionState, eventType: anyInput)
    }

    static var isLocked: Bool {
        let session = CGSessionCopyCurrentDictionary() as? [String: Any]
        let onConsole = session?["kCGSSessionOnConsoleKey"] as? Bool ?? false
        return !onConsole || session?["CGSSessionScreenIsLocked"] as? Bool == true
    }

    static var isRunning: Bool {
        !NSRunningApplication.runningApplications(withBundleIdentifier: engineBundleID).isEmpty
    }

    static func launch() {
        let configuration = NSWorkspace.OpenConfiguration()
        configuration.activates = true
        NSWorkspace.shared.openApplication(at: engineURL, configuration: configuration)
    }
}
