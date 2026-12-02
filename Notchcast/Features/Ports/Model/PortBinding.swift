import Foundation

/// The local end of one listening TCP socket, as the kernel reported it.
struct PortBinding: Hashable, Sendable {
    /// Numeric, as `inet_ntop` writes it: `0.0.0.0`, `::`, `127.0.0.1`, `::1`, `192.168.1.4`.
    let address: String
    let port: Int

    /// A wildcard bind reads as `*`, the way `lsof` shows it, so IPv4 and IPv6 collapse into one.
    var displayAddress: String {
        PortExposure.classify(address) == .allInterfaces ? "*" : address
    }
}

/// Who can reach a listener, judged by its bind address. Ordered by reach, narrowest first.
enum PortExposure: Int, Comparable, Sendable, CaseIterable {
    case loopback
    case specificInterface
    case allInterfaces

    static func < (lhs: Self, rhs: Self) -> Bool { lhs.rawValue < rhs.rawValue }

    static func classify(_ address: String) -> PortExposure {
        let bare = address.trimmingCharacters(in: CharacterSet(charactersIn: "[]"))
        switch bare {
        case "", "*", "0.0.0.0", "::", "::ffff:0.0.0.0": return .allInterfaces
        case "localhost", "::1": return .loopback
        default:
            let mapped = bare.hasPrefix("::ffff:") ? String(bare.dropFirst("::ffff:".count)) : bare
            return mapped.hasPrefix("127.") ? .loopback : .specificInterface
        }
    }

    var title: String {
        switch self {
        case .loopback: String(localized: "This Mac only")
        case .specificInterface: String(localized: "One network interface")
        case .allInterfaces: String(localized: "Reachable from the network")
        }
    }
}
