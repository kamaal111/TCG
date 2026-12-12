import Foundation

public struct CardTag: Codable, Hashable, Identifiable, Sendable {
    public let id: UUID
    public let name: String
    public let colorHex: String

    public init(id: UUID, name: String, colorHex: String) {
        self.id = id
        self.name = name
        self.colorHex = colorHex
    }

    private enum CodingKeys: String, CodingKey {
        case id, name
        case colorHex = "color_hex"
    }
}

public struct NewCardTag: Codable, Hashable, Sendable {
    public let name: String
    public let colorHex: String

    public init(name: String, colorHex: String) {
        self.name = name
        self.colorHex = colorHex
    }

    private enum CodingKeys: String, CodingKey {
        case name
        case colorHex = "color_hex"
    }
}

public enum CardTagSelection: Codable, Equatable, Sendable {
    case existing(UUID)
    case new(NewCardTag)
}

public struct CardTagsPage: Equatable, Sendable {
    public let entries: [CardTag]
    public let nextCursor: String?

    public init(entries: [CardTag], nextCursor: String?) {
        self.entries = entries
        self.nextCursor = nextCursor
    }
}
