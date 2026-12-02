import Foundation

/// One colour in Color Picker's history: picked, extracted, converted or generated.
struct SavedColor: Identifiable, Hashable, Sendable {
    let id: UUID
    let color: ColorValue
    /// When it was last picked or copied; history lists newest first.
    var date: Date
    var title: String?
    var isFavorite: Bool
    /// A slash path such as `Work/Calendar`, normalised by `ColorGroups.normalize`.
    var group: String?

    init(
        id: UUID = UUID(), color: ColorValue, date: Date, title: String? = nil,
        isFavorite: Bool = false, group: String? = nil
    ) {
        self.id = id
        self.color = color
        self.date = date
        self.title = title
        self.isFavorite = isFavorite
        self.group = group
    }

    /// Eight hex digits: two picks that round to the same stored colour are one entry.
    var key: String { ColorFormat.hexWithAlpha.string(for: color) }

    /// Favourites and grouped colours are kept; only plain history ages out.
    var isKept: Bool { isFavorite || group != nil }
}

extension SavedColor: Codable {
    private enum CodingKeys: String, CodingKey {
        case id, color, date, title, isFavorite, group
    }

    init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let hex = try container.decode(String.self, forKey: .color)
        guard let color = ColorValue.parse(hex) else {
            throw DecodingError.dataCorruptedError(
                forKey: .color, in: container, debugDescription: "Not a colour: \(hex)")
        }
        self.init(
            id: try container.decode(UUID.self, forKey: .id), color: color,
            date: try container.decode(Date.self, forKey: .date),
            title: try container.decodeIfPresent(String.self, forKey: .title),
            isFavorite: try container.decodeIfPresent(Bool.self, forKey: .isFavorite) ?? false,
            group: try container.decodeIfPresent(String.self, forKey: .group))
    }

    func encode(to encoder: any Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(id, forKey: .id)
        try container.encode(key, forKey: .color)
        try container.encode(date, forKey: .date)
        try container.encodeIfPresent(title, forKey: .title)
        try container.encode(isFavorite, forKey: .isFavorite)
        try container.encodeIfPresent(group, forKey: .group)
    }
}
