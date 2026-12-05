import Foundation

public struct CardSearchIdentifier: Codable, Hashable, Sendable {
    let setIDs: Set<String>
    let collectorNumber: String
    let printedNumber: String
}

struct CardNumberSearch {
    enum Kind {
        case collector
        case printed
        case shorthand
    }

    let qualifier: String
    let kind: Kind
    private let number: String

    init?(game: ClientCardGame, query: String) {
        let query = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let search = Self.marked(game: game, query: query) ?? Self.shorthand(game: game, query: query) else {
            return nil
        }
        self = search
    }

    private init(qualifier: String, number: String, kind: Kind) {
        self.qualifier = qualifier
        self.number = number
        self.kind = kind
    }

    func matches(_ printedNumber: String) -> Bool {
        let printed = printedNumber.trimmingCharacters(in: .whitespacesAndNewlines)
        let marked = Self.markedParts(printed)
        let unmarked = if let marked, marked.qualifier.isEmpty { marked.number } else { printed }
        let value = Self.normalize(unmarked)
        switch kind {
        case .collector:
            return Self.collectorNumber(value) == number
        case .printed:
            return value == number
        case .shorthand:
            return printedNumber.uppercased() == number
        }
    }

    static func matchesCatalog(_ query: String, card: Card, identifiers: [CardSearchIdentifier]) -> Bool {
        guard card.game == .pokemon else { return false }
        guard !identifiers.isEmpty else { return false }
        let alias = Self(game: .pokemon, query: query)
        let words = query.split(whereSeparator: \.isWhitespace)
        let number = alias?.number ?? String(words.last ?? "").uppercased()
        let qualifier =
            alias?.qualifier.split(whereSeparator: \.isWhitespace).joined(separator: " ")
            ?? words.dropLast().joined(separator: " ")
        let promo = number.wholeMatch(of: CardSearchRules.pokemonPromo)
        let promoSet = promo.flatMap { CardSearchRules.pokemonPromoExpansions[String($0.2)] }
        let setIDs = pokemonSetIDs(qualifier: qualifier, number: number, hasPromoSuffix: promo != nil)

        guard !setIDs.isEmpty || promoSet != nil else { return false }
        let nameMatches =
            !setIDs.isEmpty || qualifier.isEmpty || card.name.range(of: qualifier, options: .caseInsensitive) != nil
            || card.englishSearchAlias?.range(of: qualifier, options: .caseInsensitive) != nil
        guard nameMatches else { return false }

        let printed = isPrintedNumber(game: .pokemon, number: number)
        let collector = collectorNumber(number)
        let promoCollector = promo.map { collectorNumber(String($0.1)) }
        return identifiers.contains { identifier in
            guard setIDs.isEmpty || !identifier.setIDs.isDisjoint(with: setIDs) else { return false }
            if printed ? identifier.printedNumber == number : identifier.collectorNumber == collector {
                return true
            }
            return promoSet.map { identifier.setIDs.contains($0) } == true
                && identifier.collectorNumber == promoCollector
        }
    }

    private static func pokemonSetIDs(qualifier: String, number: String, hasPromoSuffix: Bool) -> Set<String> {
        let code = qualifier.lowercased()
        let isSet =
            code.wholeMatch(of: CardSearchRules.pokemonSetCode) != nil
            || (hasPromoSuffix && CardSearchRules.pokemonPromoExpansions.values.contains(code))
        guard isSet else { return [] }
        guard isPrintedNumber(game: .pokemon, number: number) || number.wholeMatch(of: #/[0-9]+/#) != nil else {
            return []
        }
        return code.contains("_") ? [code] : [code, "\(code)_ja"]
    }

    private static func markedParts(_ query: String) -> (qualifier: String, number: String)? {
        guard let match = query.wholeMatch(of: CardSearchRules.marked) else {
            return nil
        }
        return (match.1.map(String.init) ?? "", String(match.2))
    }

    private static func marked(game: ClientCardGame, query: String) -> Self? {
        guard let parts = markedParts(query) else { return nil }
        let number = normalize(parts.number)
        let rules = game == .onePiece ? CardSearchRules.onePieceMarked : CardSearchRules.pokemonMarked
        for rule in rules {
            switch rule {
            case .pair:
                if let shorthand = shorthand(game: game, query: number), shorthand.qualifier.isEmpty {
                    return Self(qualifier: parts.qualifier, number: shorthand.number, kind: .printed)
                }
            case .printed:
                if isPrintedNumber(game: game, number: number) {
                    return Self(qualifier: parts.qualifier, number: number, kind: .printed)
                }
            case .collector:
                if number.wholeMatch(of: CardSearchRules.pokemonCollector) != nil {
                    return Self(qualifier: parts.qualifier, number: collectorNumber(number), kind: .collector)
                }
            }
        }
        return nil
    }

    private static func isPrintedNumber(game: ClientCardGame, number: String) -> Bool {
        switch game {
        case .onePiece:
            return number.wholeMatch(of: CardSearchRules.onePiecePrinted) != nil
        case .pokemon:
            return number.wholeMatch(of: CardSearchRules.pokemonPrinted) != nil
                || number.wholeMatch(of: CardSearchRules.pokemonPromo) != nil
        }
    }

    private static func normalize(_ number: String) -> String {
        number.trimmingCharacters(in: .whitespacesAndNewlines).precomposedStringWithCompatibilityMapping.uppercased()
    }

    private static func collectorNumber(_ printed: String) -> String {
        let number = String(printed.prefix { $0 != "/" })
        guard number.wholeMatch(of: #/[0-9]+/#) != nil else { return number }
        let significant = number.drop(while: { $0 == "0" })
        return significant.isEmpty ? "0" : String(significant)
    }

    private static func shorthand(game: ClientCardGame, query: String) -> Self? {
        guard let pair = query.wholeMatch(of: CardSearchRules.pair) else {
            return nil
        }
        let (qualifier, first, separator, second) = (pair.1.map(String.init) ?? "", pair.2, pair.3, pair.4)
        switch game {
        case .pokemon:
            let joiner = CardSearchRules.pokemonPairSeparator
            guard separator != joiner else { return nil }
            return Self(qualifier: qualifier, number: "\(first)\(joiner)\(second)", kind: .shorthand)
        case .onePiece:
            let setWidth = CardSearchRules.onePieceSetWidth
            let cardWidth = CardSearchRules.onePieceCardWidth
            guard first.count <= setWidth, second.count <= cardWidth else { return nil }
            let set = String(repeating: "0", count: setWidth - first.count) + first
            let card = String(repeating: "0", count: cardWidth - second.count) + second
            let prefix = CardSearchRules.onePiecePairPrefix
            let joiner = CardSearchRules.onePiecePairSeparator
            return Self(qualifier: qualifier, number: "\(prefix)\(set)\(joiner)\(card)", kind: .shorthand)
        }
    }
}
