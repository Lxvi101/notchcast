import Foundation

/// A YAML value as frontmatter uses it; a plain scalar keeps whether YAML would type it.
enum SkillYAMLValue: Equatable, Sendable {
    case string(String)
    case number(String)
    case bool(Bool)
    case null
    case list([SkillYAMLValue])
    case map([SkillYAMLEntry])

    var string: String? {
        if case .string(let value) = self { return value }
        return nil
    }

    var entries: [SkillYAMLEntry]? {
        if case .map(let entries) = self { return entries }
        return nil
    }

    subscript(key: String) -> SkillYAMLValue? {
        entries?.first { $0.key == key }?.value
    }
}

struct SkillYAMLEntry: Equatable, Sendable {
    let key: String
    let value: SkillYAMLValue
}

struct SkillYAMLError: Error, Equatable, Sendable {
    let line: Int
    let reason: String

    var message: String { "\(reason) at line \(line)" }
}

/// The block subset skill and agent metadata is written in: mappings, sequences, quoted, plain,
/// literal and folded scalars, and one-line flow collections. Anything else is an error.
struct SkillYAMLParser {
    private struct Line {
        let number: Int
        let indent: Int
        let text: String
    }

    private var lines: [Line] = []
    private var index = 0

    static func parse(_ source: String) throws(SkillYAMLError) -> SkillYAMLValue {
        var parser = SkillYAMLParser()
        parser.lines = try tokenize(source)
        guard let first = parser.peek() else { return .null }
        let value = try parser.parseBlock(indent: first.indent)
        if let extra = parser.peek() {
            throw SkillYAMLError(line: extra.number, reason: "Unexpected indentation")
        }
        return value
    }

    private static func tokenize(_ source: String) throws(SkillYAMLError) -> [Line] {
        var result: [Line] = []
        var normalized = source.replacingOccurrences(of: "\r\n", with: "\n")
        // The final line break ends the last line; it does not start an empty one.
        if normalized.hasSuffix("\n") { normalized.removeLast() }
        for (offset, raw) in normalized.split(separator: "\n", omittingEmptySubsequences: false)
            .enumerated()
        {
            let text = String(raw)
            let indent = text.prefix { $0 == " " }.count
            let rest = text.dropFirst(indent)
            if rest.first == "\t" {
                throw SkillYAMLError(line: offset + 1, reason: "Tabs are not allowed in indentation")
            }
            result.append(Line(number: offset + 1, indent: indent, text: String(rest)))
        }
        return result
    }

    private static func isBlank(_ line: Line) -> Bool {
        let trimmed = line.text.trimmingCharacters(in: .whitespaces)
        return trimmed.isEmpty || trimmed.hasPrefix("#")
    }

    private mutating func peek() -> Line? {
        while index < lines.count, Self.isBlank(lines[index]) { index += 1 }
        return index < lines.count ? lines[index] : nil
    }

    private mutating func parseBlock(indent: Int) throws(SkillYAMLError) -> SkillYAMLValue {
        guard let line = peek(), line.indent >= indent else { return .null }
        if Self.isSequenceItem(line.text) { return try parseSequence(indent: line.indent) }
        if Self.splitKey(line.text) != nil { return try parseMapping(indent: line.indent) }
        index += 1
        return try parseInlineValue(line.text, line: line, parentIndent: line.indent - 1)
    }

    private static func isSequenceItem(_ text: String) -> Bool {
        text == "-" || text.hasPrefix("- ")
    }

    private mutating func parseSequence(indent: Int) throws(SkillYAMLError) -> SkillYAMLValue {
        var items: [SkillYAMLValue] = []
        while let line = peek(), line.indent == indent, Self.isSequenceItem(line.text) {
            index += 1
            let rest = String(line.text.dropFirst(1)).trimmingCharacters(in: .whitespaces)
            if rest.isEmpty {
                items.append(try parseBlock(indent: indent + 1))
                continue
            }
            let contentIndent = indent + 1 + line.text.dropFirst().prefix { $0 == " " }.count
            if Self.splitKey(rest) != nil, !rest.hasPrefix("\""), !rest.hasPrefix("'") {
                lines.insert(Line(number: line.number, indent: contentIndent, text: rest), at: index)
                items.append(try parseMapping(indent: contentIndent))
            } else {
                items.append(try parseInlineValue(rest, line: line, parentIndent: indent))
            }
        }
        if let line = peek(), line.indent > indent {
            throw SkillYAMLError(line: line.number, reason: "Unexpected indentation")
        }
        return .list(items)
    }

    private mutating func parseMapping(indent: Int) throws(SkillYAMLError) -> SkillYAMLValue {
        var entries: [SkillYAMLEntry] = []
        while let line = peek(), line.indent == indent {
            guard let (key, rest) = Self.splitKey(line.text) else {
                throw SkillYAMLError(line: line.number, reason: "Expected a key")
            }
            if entries.contains(where: { $0.key == key }) {
                throw SkillYAMLError(line: line.number, reason: "Duplicate key \"\(key)\"")
            }
            index += 1
            let value: SkillYAMLValue
            if rest.isEmpty {
                if let next = peek(), next.indent == indent, Self.isSequenceItem(next.text) {
                    value = try parseSequence(indent: indent)
                } else if let next = peek(), next.indent > indent {
                    value = try parseBlock(indent: indent + 1)
                } else {
                    value = .null
                }
            } else {
                value = try parseInlineValue(rest, line: line, parentIndent: indent)
            }
            entries.append(SkillYAMLEntry(key: key, value: value))
        }
        if let line = peek(), line.indent > indent {
            throw SkillYAMLError(line: line.number, reason: "Unexpected indentation")
        }
        return .map(entries)
    }

    /// `key: value`, with the key optionally quoted; nil when the line is not a mapping entry.
    private static func splitKey(_ text: String) -> (String, String)? {
        if let quote = text.first, quote == "\"" || quote == "'" {
            guard let (key, consumed) = try? scanQuoted(text, line: 0) else { return nil }
            let after = text.dropFirst(consumed)
            guard after.hasPrefix(":") else { return nil }
            let rest = after.dropFirst()
            guard rest.isEmpty || rest.first == " " else { return nil }
            return (key, stripComment(String(rest)).trimmingCharacters(in: .whitespaces))
        }
        var previous: Character = " "
        for (offset, character) in text.enumerated() {
            if character == "#", previous == " " { return nil }
            if character == ":" {
                let after = text.dropFirst(offset + 1)
                guard after.isEmpty || after.first == " " else {
                    previous = character
                    continue
                }
                let key = String(text.prefix(offset)).trimmingCharacters(in: .whitespaces)
                guard !key.isEmpty, !key.hasPrefix("["), !key.hasPrefix("{") else { return nil }
                return (key, stripComment(String(after)).trimmingCharacters(in: .whitespaces))
            }
            previous = character
        }
        return nil
    }

    /// Trailing ` # comment` outside quotes, which only plain values and indicators can carry.
    private static func stripComment(_ text: String) -> String {
        let trimmed = text.trimmingCharacters(in: .whitespaces)
        if trimmed.hasPrefix("\"") || trimmed.hasPrefix("'") { return text }
        var previous: Character = " "
        for (offset, character) in text.enumerated() {
            if character == "#", previous == " " || previous == "\t" {
                return String(text.prefix(offset))
            }
            previous = character
        }
        return text
    }

    private mutating func parseInlineValue(
        _ text: String, line: Line, parentIndent: Int
    ) throws(SkillYAMLError) -> SkillYAMLValue {
        let trimmed = text.trimmingCharacters(in: .whitespaces)
        if let first = trimmed.first, first == "|" || first == ">" {
            return .string(try blockScalar(header: trimmed, line: line, parentIndent: parentIndent))
        }
        if let first = trimmed.first, first == "\"" || first == "'" {
            var source = trimmed
            while true {
                let scanned: (String, Int)
                do throws(SkillYAMLError) {
                    scanned = try Self.scanQuoted(source, line: line.number)
                } catch {
                    guard error.reason == Self.unterminated, index < lines.count else { throw error }
                    source += "\n" + lines[index].text
                    index += 1
                    continue
                }
                let after = Self.stripComment(String(source.dropFirst(scanned.1)))
                guard after.trimmingCharacters(in: .whitespaces).isEmpty else {
                    throw SkillYAMLError(line: line.number, reason: "Unexpected text after a quote")
                }
                return .string(scanned.0)
            }
        }
        if let first = trimmed.first, first == "[" || first == "{" {
            var source = trimmed
            while Self.flowDepth(source) > 0, index < lines.count {
                source += " " + lines[index].text
                index += 1
            }
            var scanner = FlowScanner(characters: Array(source), line: line.number)
            let value = try scanner.parseValue()
            scanner.skipSpaces()
            guard scanner.isAtEnd || scanner.peek() == "#" else {
                throw SkillYAMLError(line: line.number, reason: "Unexpected text after a collection")
            }
            return value
        }
        var plain = trimmed
        while let next = peekRaw(), next.indent > parentIndent, !Self.isBlank(next),
            Self.splitKey(next.text) == nil
        {
            if Self.isSequenceItem(next.text), next.indent <= line.indent { break }
            plain += " " + Self.stripComment(next.text).trimmingCharacters(in: .whitespaces)
            index += 1
        }
        return Self.typedPlain(plain)
    }

    private func peekRaw() -> Line? {
        index < lines.count ? lines[index] : nil
    }

    private static func isBlankRaw(_ line: Line) -> Bool {
        line.text.trimmingCharacters(in: .whitespaces).isEmpty
    }

    private static let unterminated = "Unterminated quoted string"

    /// The value and how many characters of `text` the quoted span took, quotes included.
    private static func scanQuoted(
        _ text: String, line: Int
    ) throws(SkillYAMLError) -> (String, Int) {
        let characters = Array(text)
        guard let quote = characters.first else {
            throw SkillYAMLError(line: line, reason: unterminated)
        }
        var value = ""
        var position = 1
        var pendingBreaks = 0
        func flushBreaks() {
            if pendingBreaks == 1 {
                value += " "
            } else if pendingBreaks > 1 {
                value += String(repeating: "\n", count: pendingBreaks - 1)
            }
            pendingBreaks = 0
        }
        while position < characters.count {
            let character = characters[position]
            if character == "\n" {
                while value.last == " " { value.removeLast() }
                pendingBreaks += 1
                position += 1
                while position < characters.count, characters[position] == " " { position += 1 }
                continue
            }
            flushBreaks()
            if quote == "'" {
                if character == "'" {
                    if position + 1 < characters.count, characters[position + 1] == "'" {
                        value.append("'")
                        position += 2
                        continue
                    }
                    return (value, position + 1)
                }
                value.append(character)
                position += 1
                continue
            }
            if character == "\"" { return (value, position + 1) }
            if character == "\\" {
                guard position + 1 < characters.count else { break }
                let escape = characters[position + 1]
                position += 2
                switch escape {
                case "n": value.append("\n")
                case "t": value.append("\t")
                case "r": value.append("\r")
                case "0": value.append("\0")
                case "\"", "\\", "/", " ": value.append(escape)
                case "\n":
                    while position < characters.count, characters[position] == " " { position += 1 }
                case "x", "u", "U":
                    let width = escape == "x" ? 2 : escape == "u" ? 4 : 8
                    guard position + width <= characters.count,
                        let scalar = UInt32(String(characters[position..<position + width]), radix: 16)
                            .flatMap(Unicode.Scalar.init)
                    else { throw SkillYAMLError(line: line, reason: "Invalid escape") }
                    value.unicodeScalars.append(scalar)
                    position += width
                default:
                    throw SkillYAMLError(line: line, reason: "Invalid escape")
                }
                continue
            }
            value.append(character)
            position += 1
        }
        throw SkillYAMLError(line: line, reason: unterminated)
    }

    private mutating func blockScalar(
        header: String, line: Line, parentIndent: Int
    ) throws(SkillYAMLError) -> String {
        let indicators = Self.stripComment(String(header.dropFirst())).trimmingCharacters(in: .whitespaces)
        var chomping: Character = "c"
        var explicitIndent: Int?
        for character in indicators {
            if character == "-" || character == "+" {
                chomping = character
            } else if let digit = character.wholeNumberValue, digit > 0 {
                explicitIndent = digit
            } else {
                throw SkillYAMLError(line: line.number, reason: "Invalid block scalar header")
            }
        }
        let folded = header.first == ">"
        var collected: [Line] = []
        while index < lines.count {
            let next = lines[index]
            if Self.isBlankRaw(next) || next.indent > parentIndent {
                collected.append(next)
                index += 1
            } else {
                break
            }
        }
        let contentIndent =
            explicitIndent.map { parentIndent + $0 }
            ?? collected.first(where: { !Self.isBlankRaw($0) })?.indent ?? (parentIndent + 1)
        var trailingBlank = 0
        while let last = collected.last, Self.isBlankRaw(last) {
            collected.removeLast()
            trailingBlank += 1
        }
        let texts = collected.map { entry -> String in
            if Self.isBlankRaw(entry) { return "" }
            let extra = max(entry.indent - contentIndent, 0)
            return String(repeating: " ", count: extra) + entry.text
        }
        var body: String
        if folded {
            body = ""
            var previousWasText = false
            for (offset, text) in texts.enumerated() {
                let indented = text.hasPrefix(" ")
                if offset > 0 {
                    if text.isEmpty {
                        body += "\n"
                        previousWasText = false
                        continue
                    }
                    body += previousWasText && !indented ? " " : (previousWasText ? "\n" : "")
                }
                body += text
                previousWasText = !text.isEmpty && !indented
            }
        } else {
            body = texts.joined(separator: "\n")
        }
        switch chomping {
        case "-": return body
        case "+": return body + String(repeating: "\n", count: (texts.isEmpty ? 0 : 1) + trailingBlank)
        default: return texts.isEmpty ? "" : body + "\n"
        }
    }

    private static func flowDepth(_ text: String) -> Int {
        var depth = 0
        var quote: Character?
        for character in text {
            if let open = quote {
                if character == open { quote = nil }
                continue
            }
            switch character {
            case "\"", "'": quote = character
            case "[", "{": depth += 1
            case "]", "}": depth -= 1
            default: break
            }
        }
        return depth
    }

    static func typedPlain(_ raw: String) -> SkillYAMLValue {
        let text = raw.trimmingCharacters(in: .whitespaces)
        switch text {
        case "", "~", "null", "Null", "NULL": return .null
        case "true", "True", "TRUE": return .bool(true)
        case "false", "False", "FALSE": return .bool(false)
        case ".inf", ".Inf", ".INF", "-.inf", "+.inf", ".nan", ".NaN", ".NAN": return .number(text)
        default: break
        }
        if text.range(of: #"^[-+]?[0-9]+$"#, options: .regularExpression) != nil
            || text.range(of: #"^0o[0-7]+$"#, options: .regularExpression) != nil
            || text.range(of: #"^0x[0-9a-fA-F]+$"#, options: .regularExpression) != nil
            || text.range(
                of: #"^[-+]?(\.[0-9]+|[0-9]+(\.[0-9]*)?)([eE][-+]?[0-9]+)?$"#, options: .regularExpression)
                != nil
        {
            return .number(text)
        }
        return .string(text)
    }

    /// One-line `[a, b]` and `{k: v}` collections.
    private struct FlowScanner {
        let characters: [Character]
        let line: Int
        var position = 0

        var isAtEnd: Bool { position >= characters.count }

        func peek() -> Character? { isAtEnd ? nil : characters[position] }

        mutating func skipSpaces() {
            while let character = peek(), character == " " || character == "\n" { position += 1 }
        }

        mutating func parseValue() throws(SkillYAMLError) -> SkillYAMLValue {
            skipSpaces()
            switch peek() {
            case "[": return try parseList()
            case "{": return try parseMap()
            case "\"", "'":
                let (value, consumed) = try SkillYAMLParser.scanQuoted(
                    String(characters[position...]), line: line)
                position += consumed
                return .string(value)
            default:
                return SkillYAMLParser.typedPlain(scanPlain())
            }
        }

        private mutating func scanPlain() -> String {
            var text = ""
            while let character = peek(), !",]}".contains(character) {
                if character == ":", position + 1 < characters.count, characters[position + 1] == " " {
                    break
                }
                text.append(character)
                position += 1
            }
            return text
        }

        private mutating func parseList() throws(SkillYAMLError) -> SkillYAMLValue {
            position += 1
            var items: [SkillYAMLValue] = []
            skipSpaces()
            if peek() == "]" {
                position += 1
                return .list(items)
            }
            while true {
                items.append(try parseValue())
                skipSpaces()
                switch peek() {
                case ",":
                    position += 1
                    skipSpaces()
                    if peek() == "]" {
                        position += 1
                        return .list(items)
                    }
                case "]":
                    position += 1
                    return .list(items)
                default:
                    throw SkillYAMLError(line: line, reason: "Unterminated flow sequence")
                }
            }
        }

        private mutating func parseMap() throws(SkillYAMLError) -> SkillYAMLValue {
            position += 1
            var entries: [SkillYAMLEntry] = []
            skipSpaces()
            if peek() == "}" {
                position += 1
                return .map(entries)
            }
            while true {
                skipSpaces()
                let keyValue = try parseValue()
                guard case .string(let key) = keyValue else {
                    if case .number(let text) = keyValue {
                        entries.append(try entry(key: text))
                    } else {
                        throw SkillYAMLError(line: line, reason: "Expected a key")
                    }
                    if try finishMapEntry() { return .map(entries) }
                    continue
                }
                entries.append(try entry(key: key))
                if try finishMapEntry() { return .map(entries) }
            }
        }

        private mutating func entry(key: String) throws(SkillYAMLError) -> SkillYAMLEntry {
            skipSpaces()
            guard peek() == ":" else { throw SkillYAMLError(line: line, reason: "Expected \":\"") }
            position += 1
            return SkillYAMLEntry(key: key, value: try parseValue())
        }

        /// True once the closing brace is consumed.
        private mutating func finishMapEntry() throws(SkillYAMLError) -> Bool {
            skipSpaces()
            switch peek() {
            case ",":
                position += 1
                skipSpaces()
                if peek() == "}" {
                    position += 1
                    return true
                }
                return false
            case "}":
                position += 1
                return true
            default:
                throw SkillYAMLError(line: line, reason: "Unterminated flow mapping")
            }
        }
    }
}
