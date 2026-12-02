import Foundation

/// Which kinds of sleep a session holds off, as IOKit power assertion types.
struct KeepAwakeOptions: Equatable, Sendable {
    var preventsDisplaySleep = true
    var preventsSystemSleep = true
    var preventsDiskSleep = true
    /// Lid closed or idle alike, but only while on AC power: IOKit ignores it on battery.
    var preventsSleepOnAC = false
    /// Only means something while the display is held on, since that is what blocks it.
    var allowsScreenSaver = false

    enum Assertion: String, CaseIterable, Sendable {
        case displayIdle = "PreventUserIdleDisplaySleep"
        case systemIdle = "PreventUserIdleSystemSleep"
        case diskIdle = "PreventDiskIdle"
        case system = "PreventSystemSleep"
    }

    /// With every box cleared a session would hold nothing, so it keeps the system awake.
    var assertions: [Assertion] {
        var held: [Assertion] = []
        if preventsDisplaySleep { held.append(.displayIdle) }
        if preventsSystemSleep { held.append(.systemIdle) }
        if preventsDiskSleep { held.append(.diskIdle) }
        if preventsSleepOnAC { held.append(.system) }
        return held.isEmpty ? [.systemIdle] : held
    }

    var watchesScreenSaver: Bool { preventsDisplaySleep && allowsScreenSaver }
}
