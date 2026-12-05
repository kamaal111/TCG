import Foundation

public enum CollectionKind: String, Codable, Hashable, Sendable {
    case regular
    case display
}

public struct BinderSlot: Codable, Hashable, Sendable {
    public let id: UUID?
    public let row: Int
    public let column: Int
    public let cardID: Card.ID?
    public let quantity: Int
    public let label: String?
    public let wishlistPrintingKey: String?

    public init(row: Int, column: Int, cardID: Card.ID, quantity: Int) {
        self.init(
            row: row,
            column: column,
            cardID: cardID,
            quantity: quantity,
            id: nil,
            label: nil,
            wishlistPrintingKey: nil
        )
    }

    public init(row: Int, column: Int, id: UUID?) {
        self.init(row: row, column: column, cardID: nil, quantity: 0, id: id, label: nil, wishlistPrintingKey: nil)
    }

    public init(
        row: Int,
        column: Int,
        cardID: Card.ID?,
        quantity: Int,
        id: UUID?,
        label: String?,
        wishlistPrintingKey: String?
    ) {
        self.id = id
        self.row = row
        self.column = column
        self.cardID = cardID
        self.quantity = quantity
        self.label = label
        self.wishlistPrintingKey = wishlistPrintingKey
    }

    public func placed(row: Int, column: Int) -> Self {
        Self(
            row: row,
            column: column,
            cardID: cardID,
            quantity: quantity,
            id: id,
            label: label,
            wishlistPrintingKey: wishlistPrintingKey
        )
    }

    private enum CodingKeys: String, CodingKey {
        case id, row, column, quantity, label
        case cardID = "card_id"
        case wishlistPrintingKey = "wishlist_printing_key"
    }
}

public struct BinderPage: Codable, Hashable, Identifiable, Sendable {
    public let id: UUID
    public var slots: [BinderSlot]

    public init(id: UUID, slots: [BinderSlot]) {
        self.id = id
        self.slots = slots
    }
}

public struct CardCollectionSummary: Codable, Hashable, Identifiable, Sendable {
    public let id: UUID
    public let name: String
    public let isUnfiled: Bool
    public let revision: Int
    public var kind: CollectionKind? = nil
    public var dependencyOnly: Bool? = nil

    public var isDisplay: Bool { kind == .display }

    private enum CodingKeys: String, CodingKey {
        case id, name, revision, kind
        case dependencyOnly = "dependency_only"
        case isUnfiled = "is_unfiled"
    }
}

public struct CardBinderCollection: Codable, Hashable, Identifiable, Sendable {
    public let id: UUID
    public var name: String
    public let isUnfiled: Bool
    public var columns: Int
    public var rows: Int
    public var revision: Int
    public var pages: [BinderPage]
    public var kind: CollectionKind? = nil
    public var dependencyOnly: Bool? = nil
    public var wishlistPreviews: [WishlistSlotPreview]? = nil

    public var isDisplay: Bool { kind == .display }

    public var summary: CardCollectionSummary {
        CardCollectionSummary(
            id: id,
            name: name,
            isUnfiled: isUnfiled,
            revision: revision,
            kind: kind,
            dependencyOnly: dependencyOnly
        )
    }

    public func allocatedCopies(of cardID: UUID) -> Int {
        pages.reduce(0) { sum, page in sum + page.slots.reduce(0) { $0 + ($1.cardID == cardID ? $1.quantity : 0) } }
    }

    private enum CodingKeys: String, CodingKey {
        case id, name, columns, rows, revision, pages, kind
        case wishlistPreviews = "wishlist_previews"
        case dependencyOnly = "dependency_only"
        case isUnfiled = "is_unfiled"
    }
}

public struct CollectionBackup: Codable, Sendable {
    public static let currentVersion = 2

    public let version: Int
    public let collections: [CardBinderCollection]
    public let cards: [ImportCardPayload]
    public var wishlist: [CollectionBackupWishlistPrinting]? = nil
}

public struct ImportCollectionBackupResult: Codable, Sendable {
    public let importedCount: Int
    public let updatedCount: Int
    public let skippedCount: Int
    public let collectionCount: Int

    private enum CodingKeys: String, CodingKey {
        case importedCount = "imported_count"
        case updatedCount = "updated_count"
        case skippedCount = "skipped_count"
        case collectionCount = "collection_count"
    }
}

public struct WishlistSlotPreview: Codable, Hashable, Sendable {
    public let key: String
    public let name: String
    public let imageURL: URL?
    public let ownedIn: String?

    public init(key: String, name: String, imageURL: URL?, ownedIn: String?) {
        self.key = key
        self.name = name
        self.imageURL = imageURL
        self.ownedIn = ownedIn
    }
}

public struct CollectionBackupWishlistPrinting: Codable, Sendable {
    public let id: String
    public let game: ClientCardGame
    public let name: String
    public let setName: String?
    public let cardNumber: String
    public let variantName: String?
    public let illustrator: String?
    public let englishSearchAlias: String?
    public let rarity: String?
    public let pricedOn: Date
    public let fetchedAt: Date
    public let printingKey: String
    public let originImageURL: String?

    private enum CodingKeys: String, CodingKey {
        case id, game, name, illustrator, rarity
        case setName = "set_name"
        case cardNumber = "card_number"
        case variantName = "variant_name"
        case englishSearchAlias = "english_search_alias"
        case pricedOn = "priced_on"
        case fetchedAt = "fetched_at"
        case printingKey = "printing_key"
        case originImageURL = "origin_image_url"
    }
}

public struct BinderPageCards: Sendable {
    public let cards: [CardWithPrice]
    public let slots: [BinderSlot]?
    public let wishlist: [WishlistSlotPreview]

    public init(cards: [CardWithPrice]) {
        self.init(cards: cards, slots: nil, wishlist: [])
    }

    public init(cards: [CardWithPrice], slots: [BinderSlot]?, wishlist: [WishlistSlotPreview]) {
        self.cards = cards
        self.slots = slots
        self.wishlist = wishlist
    }
}

public struct CollectionBackupPreview: Codable, Sendable {
    public let newCollectionCount: Int
    public let updatedCollectionCount: Int
    public let newCardCount: Int
    public let updatedCardCount: Int
    public let movedCardCount: Int

    private enum CodingKeys: String, CodingKey {
        case newCollectionCount = "new_collection_count"
        case updatedCollectionCount = "updated_collection_count"
        case newCardCount = "new_card_count"
        case updatedCardCount = "updated_card_count"
        case movedCardCount = "moved_card_count"
    }
}
