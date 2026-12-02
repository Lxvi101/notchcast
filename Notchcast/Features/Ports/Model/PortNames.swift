import Foundation

/// A TCP port number as typed: digits, an optional leading `:`, and nothing a socket can't bind.
enum PortNumber {
    static let range = 1...65_535

    static func parse(_ text: String) -> Int? {
        var digits = Substring(text.trimmingCharacters(in: .whitespaces))
        if digits.first == ":" { digits = digits.dropFirst() }
        guard (1...5).contains(digits.count), digits.allSatisfy(\.isASCII),
            digits.allSatisfy(\.isNumber), let port = Int(digits), range.contains(port)
        else { return nil }
        return port
    }
}

/// The user's labels for ports, stored as a dictionary keyed by the port's decimal string.
struct PortNames: Equatable, Sendable {
    private(set) var byPort: [Int: String]

    init(_ byPort: [Int: String] = [:]) {
        self.byPort = byPort.filter { PortNumber.range.contains($0.key) && !$0.value.isEmpty }
    }

    /// What defaults and settings.json hold; an entry that isn't a port and a name is dropped.
    init(stored: [String: String]) {
        var byPort: [Int: String] = [:]
        for (key, value) in stored {
            let name = value.trimmingCharacters(in: .whitespacesAndNewlines)
            guard let port = PortNumber.parse(key), !name.isEmpty else { continue }
            byPort[port] = name
        }
        self.byPort = byPort
    }

    var stored: [String: String] {
        Dictionary(uniqueKeysWithValues: byPort.map { (String($0.key), $0.value) })
    }

    subscript(port: Int) -> String? { byPort[port] }

    var isEmpty: Bool { byPort.isEmpty }

    /// Lowest port first, the order Named Ports lists them in.
    var entries: [NamedPort] {
        byPort.map { NamedPort(port: $0.key, name: $0.value) }.sorted { $0.port < $1.port }
    }

    func setting(_ name: String, for port: Int) -> PortNames {
        var copy = byPort
        copy[port] = name.trimmingCharacters(in: .whitespacesAndNewlines)
        return PortNames(copy)
    }

    func removing(_ port: Int) -> PortNames {
        var copy = byPort
        copy[port] = nil
        return PortNames(copy)
    }

    /// Every word has to land on the port or the name.
    func matching(_ query: String) -> [NamedPort] {
        let terms = query.split(whereSeparator: \.isWhitespace).map {
            $0.trimmingCharacters(in: CharacterSet(charactersIn: ":")).lowercased()
        }.filter { !$0.isEmpty }
        guard !terms.isEmpty else { return entries }
        return entries.filter { entry in
            let fields = [String(entry.port), entry.name.lowercased()]
            return terms.allSatisfy { term in fields.contains { $0.contains(term) } }
        }
    }
}

struct NamedPort: Hashable, Sendable, Identifiable {
    let port: Int
    let name: String

    var id: Int { port }
}

/// A port and a name typed into Named Ports' search field, in either order: `3000 Next.js`.
struct NamedPortDraft: Hashable, Sendable {
    let port: Int
    let name: String

    static func parse(_ query: String) -> NamedPortDraft? {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let first = trimmed.firstIndex(where: \.isWhitespace),
            let last = trimmed.lastIndex(where: \.isWhitespace)
        else { return nil }
        if let port = PortNumber.parse(String(trimmed[..<first])) {
            return draft(port: port, name: trimmed[first...])
        }
        if let port = PortNumber.parse(String(trimmed[trimmed.index(after: last)...])) {
            return draft(port: port, name: trimmed[...last])
        }
        return nil
    }

    private static func draft(port: Int, name: Substring) -> NamedPortDraft? {
        let name = name.trimmingCharacters(in: .whitespacesAndNewlines)
        return name.isEmpty ? nil : NamedPortDraft(port: port, name: name)
    }

    /// What the field reads when a saved name is opened for editing.
    static func query(for entry: NamedPort) -> String { "\(entry.port) \(entry.name)" }
}
