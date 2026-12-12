import Foundation

package enum CollectionDestination: Hashable {
    case system(SystemCollectionID)
    case named(UUID)

    package static let allCards = Self.system(.allCards)

    package var namedID: UUID? {
        if case .named(let id) = self { return id }
        return nil
    }

    package var systemImage: String {
        switch self {
        case .system(let id): id.systemImage
        case .named: "rectangle.grid.3x2"
        }
    }

    package func available(in systemCollections: [SystemCollectionID]) -> Self {
        if case .system(let id) = self, !systemCollections.contains(id) { return .allCards }
        return self
    }
}

package enum SystemCollectionID: String, Hashable {
    case allCards = "all-cards"
    case wishlist

    package var systemImage: String {
        switch self {
        case .allCards: "rectangle.stack"
        case .wishlist: "heart"
        }
    }
}
