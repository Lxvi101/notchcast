import Foundation

/// What Generate Colors asks a model, and how its reply becomes colours.
enum ColorPalettePrompt {
    /// Model instructions stay English, like every prompt Notchcast sends.
    static let instructions = """
        You generate color palettes. Reply with one minified JSON array of hex colors and nothing \
        else, for example ["#66D3BB","#7EDDC6","#96E7D1"]. Return between 3 and 12 colors unless \
        the request names a number. Return [] when no palette fits the request.
        """

    static func message(for prompt: String) -> String {
        "Palette request: \(prompt.trimmingCharacters(in: .whitespacesAndNewlines))"
    }

    /// The first JSON array in the reply, or failing that every hex token; duplicates dropped.
    static func colors(in reply: String) -> [ColorValue] {
        let parsed = jsonStrings(in: reply) ?? hexTokens(in: reply)
        var seen = Set<String>()
        return parsed.compactMap { text in
            let token = text.trimmingCharacters(in: .whitespacesAndNewlines)
            let color = ColorValue.parse(token) ?? ColorValue.parse("#" + token)
            guard let color, seen.insert(ColorFormat.hexWithAlpha.string(for: color)).inserted
            else { return nil }
            return color
        }
    }

    private static func jsonStrings(in reply: String) -> [String]? {
        guard let open = reply.firstIndex(of: "["), let close = reply.lastIndex(of: "]"),
            open < close,
            let data = String(reply[open...close]).data(using: .utf8),
            let array = try? JSONSerialization.jsonObject(with: data) as? [Any]
        else { return nil }
        return array.compactMap { $0 as? String }
    }

    private static func hexTokens(in reply: String) -> [String] {
        reply.split(whereSeparator: { !$0.isHexDigit && $0 != "#" })
            .map(String.init)
            .filter { $0.hasPrefix("#") && [7, 9].contains($0.count) }
    }
}
