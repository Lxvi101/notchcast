import Foundation

/// The bundled colour names, each with its Oklab coordinates worked out once at load.
struct ColorNameTable: Sendable {
    /// The list a name comes from; CSS's are also what Convert Color reads by name.
    enum List: String, CaseIterable, Sendable {
        case basic, css, x11, roygbiv, ntc

        var title: String {
            switch self {
            case .basic: return String(localized: "Basic")
            case .css: return "CSS"
            case .x11: return "X11"
            case .roygbiv: return String(localized: "Rainbow")
            case .ntc: return "Name That Color"
            }
        }
    }

    struct Entry: Equatable, Sendable {
        let list: List
        let name: String
        let color: ColorValue
        fileprivate let lab: (l: Double, a: Double, b: Double)

        static func == (lhs: Entry, rhs: Entry) -> Bool {
            lhs.list == rhs.list && lhs.name == rhs.name && lhs.color == rhs.color
        }
    }

    /// A name and how far it lies from the colour asked about, in Oklab units.
    struct Match: Equatable, Sendable {
        let entry: Entry
        let distance: Double
    }

    let entries: [Entry]
    private let byName: [String: ColorValue]

    /// `list<TAB>RRGGBB<TAB>name` per line; `#` lines and anything malformed are skipped.
    init(tsv: String) {
        var entries: [Entry] = []
        for line in tsv.split(whereSeparator: \.isNewline) where !line.hasPrefix("#") {
            let fields = line.split(separator: "\t", omittingEmptySubsequences: false)
            guard fields.count == 3, let list = List(rawValue: String(fields[0])),
                let color = ColorValue.parse("#" + fields[1])
            else { continue }
            entries.append(
                Entry(list: list, name: String(fields[2]), color: color, lab: color.oklab))
        }
        self.entries = entries
        var byName: [String: ColorValue] = [:]
        for entry in entries where entry.list == .css || entry.list == .x11 {
            let key = Self.lookupKey(entry.name)
            if byName[key] == nil { byName[key] = entry.color }
        }
        self.byName = byName
    }

    /// CSS's keywords, spaces and case ignored, so `Alice Blue` reads as `aliceblue`.
    func color(named name: String) -> ColorValue? {
        byName[Self.lookupKey(name)]
    }

    /// Closest first, one row per name, since several lists spell `Red` for the same red.
    func nearest(to color: ColorValue, limit: Int, in list: List? = nil) -> [Match] {
        let target = color.oklab
        let ranked = entries.lazy
            .filter { list == nil || $0.list == list }
            .map { Match(entry: $0, distance: Self.distance($0.lab, target)) }
            .sorted { $0.distance < $1.distance }
        var seen = Set<String>()
        var matches: [Match] = []
        for match in ranked where seen.insert(Self.lookupKey(match.entry.name)).inserted {
            matches.append(match)
            if matches.count == limit { break }
        }
        return matches
    }

    /// The single best name, in the plain words the pick HUD can say.
    func name(for color: ColorValue) -> String? {
        nearest(to: color, limit: 1).first?.entry.name
    }

    private static func lookupKey(_ name: String) -> String {
        name.lowercased().filter { !$0.isWhitespace }
    }

    private static func distance(
        _ lhs: (l: Double, a: Double, b: Double), _ rhs: (l: Double, a: Double, b: Double)
    ) -> Double {
        let dl = lhs.l - rhs.l
        let da = lhs.a - rhs.a
        let db = lhs.b - rhs.b
        return (dl * dl + da * da + db * db).squareRoot()
    }
}
