import Foundation

/// Several colours as one piece of text, in the copy format the reader chose.
enum ColorExport: CaseIterable, Sendable {
    /// Semicolon-separated, the list form Convert Color and Generate Colors both read back.
    case list
    case json
    case cssClasses
    case cssVariables

    var title: String {
        switch self {
        case .list: return String(localized: "Copy Colors")
        case .json: return String(localized: "Copy Colors as JSON")
        case .cssClasses: return String(localized: "Copy Colors as CSS Classes")
        case .cssVariables: return String(localized: "Copy Colors as CSS Variables")
        }
    }

    var systemImage: String {
        switch self {
        case .list: return "doc.on.doc"
        case .json: return "curlybraces"
        case .cssClasses: return "paintbrush"
        case .cssVariables: return "dollarsign.square"
        }
    }

    func text(for colors: [ColorValue], format: ColorFormat) -> String {
        let values = colors.map { format.string(for: $0) }
        switch self {
        case .list:
            return values.joined(separator: ";")
        case .json:
            let lines = values.map { "    \"\(Self.escaped($0))\"" }.joined(separator: ",\n")
            return values.isEmpty ? "{\n  \"colors\": []\n}" : "{\n  \"colors\": [\n\(lines)\n  ]\n}"
        case .cssClasses:
            return values.enumerated()
                .map { ".color-\($0.offset + 1) {\n  color: \($0.element);\n}" }
                .joined(separator: "\n\n")
        case .cssVariables:
            let lines = values.enumerated().map { "  --color-\($0.offset + 1): \($0.element);" }
            return ([":root {"] + lines + ["}"]).joined(separator: "\n")
        }
    }

    private static func escaped(_ value: String) -> String {
        value.replacingOccurrences(of: "\\", with: "\\\\").replacingOccurrences(of: "\"", with: "\\\"")
    }
}
