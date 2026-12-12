import Foundation
import TCGClient
import TCGDomain

enum CardFormTag: Hashable, Identifiable {
    static let maximumCount = 20

    case existing(CardTag)
    case draft(NewCardTag)

    var id: String { Self.nameKey(name) }

    var name: String {
        switch self {
        case .existing(let tag): tag.name
        case .draft(let tag): tag.name
        }
    }

    var colorHex: String {
        switch self {
        case .existing(let tag): tag.colorHex
        case .draft(let tag): tag.colorHex
        }
    }

    var selection: CardTagSelection {
        switch self {
        case .existing(let tag): .existing(tag.id)
        case .draft(let tag): .new(tag)
        }
    }

    static func nameKey(_ name: String) -> String {
        name.precomposedStringWithCanonicalMapping.lowercased().precomposedStringWithCanonicalMapping
    }
}
