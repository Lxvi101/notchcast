import Foundation

extension ColorNameTable {
    /// The generated list in the app bundle; an empty table if a broken build left it out.
    static func bundled() -> ColorNameTable {
        let text = Bundle.main.url(forResource: "ColorNames", withExtension: "tsv")
            .flatMap { try? String(contentsOf: $0, encoding: .utf8) }
        return ColorNameTable(tsv: text ?? "")
    }
}
