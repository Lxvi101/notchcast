import Foundation

/// When the menu bar cup is there at all; with `.whileActive` an idle Mac has no status item.
enum KeepAwakeMenuBarVisibility: String, CaseIterable, Identifiable, Sendable {
    case always
    case whileActive
    case never

    var id: Self { self }

    func shows(isActive: Bool) -> Bool {
        switch self {
        case .always: true
        case .whileActive: isActive
        case .never: false
        }
    }

    var title: String {
        switch self {
        case .always: String(localized: "Always")
        case .whileActive: String(localized: "While Caffeinated")
        case .never: String(localized: "Never")
        }
    }
}

/// The menu bar glyph: filled while caffeinated, outlined while not.
enum KeepAwakeMenuBarIcon: String, CaseIterable, Identifiable, Sendable {
    case cup
    case mug
    case steaming
    case takeaway

    var id: Self { self }

    func symbol(isActive: Bool) -> String {
        let base =
            switch self {
            case .cup: "cup.and.saucer"
            case .mug: "mug"
            case .steaming: "cup.and.heat.waves"
            case .takeaway: "takeoutbag.and.cup.and.straw"
            }
        return isActive ? base + ".fill" : base
    }

    var title: String {
        switch self {
        case .cup: String(localized: "Cup")
        case .mug: String(localized: "Mug")
        case .steaming: String(localized: "Steaming Cup")
        case .takeaway: String(localized: "Takeaway Cup")
        }
    }
}
