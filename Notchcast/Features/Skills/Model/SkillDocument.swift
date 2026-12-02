import Foundation

/// A SKILL.md split into its YAML frontmatter and Markdown body, with the fields a reader sees.
struct SkillDocument: Equatable, Sendable {
    let raw: String
    let body: String
    /// The frontmatter's text, or nil when the file has no `---` block.
    let frontmatterSource: String?
    /// Nil when there is no frontmatter or it does not parse; the body still reads either way.
    let metadata: SkillYAMLValue?
    let metadataError: SkillYAMLError?

    init(_ raw: String) {
        self.raw = raw
        let split = Self.split(raw)
        body = split.body
        frontmatterSource = split.frontmatter
        guard let frontmatter = split.frontmatter else {
            metadata = nil
            metadataError = nil
            return
        }
        do {
            metadata = try SkillYAMLParser.parse(frontmatter)
            metadataError = nil
        } catch {
            metadata = nil
            metadataError = error
        }
    }

    var name: String? { metadata?["name"]?.string }
    var description: String? { metadata?["description"]?.string }
    var license: String? { metadata?["license"]?.string }
    var compatibility: String? { metadata?["compatibility"]?.string }

    /// A single tool is often written as a bare string rather than a one-item list.
    var allowedTools: [String] {
        switch metadata?["allowed-tools"] {
        case .string(let tool): return [tool]
        case .list(let items):
            let tools = items.compactMap(\.string)
            return tools.count == items.count ? tools : []
        default: return []
        }
    }

    /// The opening `---` must be the first line (after a BOM); the next `---` line closes it.
    static func split(_ raw: String) -> (frontmatter: String?, body: String) {
        var text = Substring(raw)
        if text.unicodeScalars.first == "\u{FEFF}" { text = text.dropFirst() }
        let lines = text.split(separator: "\n", omittingEmptySubsequences: false)
        guard let first = lines.first, isDelimiter(first) else { return (nil, raw) }
        for index in lines.indices.dropFirst() where isDelimiter(lines[index]) {
            let frontmatter = lines[1..<index].map { String($0.trimmingSuffix("\r")) }
                .joined(separator: "\n")
            let body = lines[(index + 1)...].joined(separator: "\n")
            return (frontmatter, body)
        }
        return (nil, raw)
    }

    private static func isDelimiter(_ line: Substring) -> Bool {
        guard line.hasPrefix("---") else { return false }
        return line.dropFirst(3).allSatisfy(\.isWhitespace)
    }
}

extension Substring {
    fileprivate func trimmingSuffix(_ suffix: Character) -> Substring {
        last == suffix ? dropLast() : self
    }
}
