import Foundation

/// A PID with its start time, which tells a process apart from a later one reusing the PID.
struct ProcessIdentity: Hashable, Sendable {
    let pid: Int32
    /// Microseconds since the epoch.
    let startedAt: UInt64
}

/// The process that started a listener; launchd (PID 1) and the kernel are never offered to kill.
struct ParentProcess: Hashable, Sendable {
    let pid: Int32
    /// Nil when libproc won't describe it, which also means it isn't this user's to signal.
    let identity: ProcessIdentity?
    let name: String?
    let path: String?

    var isKillable: Bool { pid > 1 && identity != nil }
}

/// A process with at least one listening TCP socket, and everything the screen shows about it.
struct ListeningProcess: Hashable, Sendable, Identifiable {
    let identity: ProcessIdentity
    let name: String
    let path: String?
    let commandLine: String?
    let uid: UInt32
    let user: String?
    let parent: ParentProcess?
    let bindings: [PortBinding]

    var id: Int32 { identity.pid }
    var pid: Int32 { identity.pid }

    /// The outermost `.app` the executable sits in, so a helper shows the app people recognise.
    var appBundlePath: String? {
        guard let path else { return nil }
        let components = path.split(separator: "/", omittingEmptySubsequences: false)
        guard let index = components.firstIndex(where: { $0.hasSuffix(".app") }) else { return nil }
        return components[...index].joined(separator: "/")
    }

    /// Every port once, lowest first; IPv4 and IPv6 binds of one port are one port.
    var ports: [Int] { Array(Set(bindings.map(\.port))).sorted() }
}
