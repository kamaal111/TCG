import Foundation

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

    private static func markedParts(_ query: String) -> (qualifier: String, number: String)? {
        guard let match = query.wholeMatch(of: #/(?s)(?:(.*\S)\s+)?(?:[#＃№]\s*|[NＮnｎ][OＯoｏ](?:[.．]\s*|\s+))(.+)/#)
        else {
            return nil
        }
        return (match.1.map(String.init) ?? "", String(match.2))
    }

    private static func marked(game: ClientCardGame, query: String) -> Self? {
        guard let parts = markedParts(query) else { return nil }
        let number = normalize(parts.number)
        if let shorthand = shorthand(game: game, query: number), shorthand.qualifier.isEmpty {
            return Self(qualifier: parts.qualifier, number: shorthand.number, kind: .printed)
        }

        switch game {
        case .onePiece:
            guard number.wholeMatch(of: #/(?:[A-Z]+[0-9]+|P)-[0-9]{3}/#) != nil else { return nil }
            return Self(qualifier: parts.qualifier, number: number, kind: .printed)
        case .pokemon:
            if number.wholeMatch(of: #/[A-Z]*[0-9]+\/(?:[A-Z]*[0-9]+|[A-Z][A-Z0-9]*(?:-[A-Z0-9]+)*)/#) != nil {
                return Self(qualifier: parts.qualifier, number: number, kind: .printed)
            }
            guard number.wholeMatch(of: #/[A-Z]*[0-9]+[A-Z]?/#) != nil else { return nil }
            return Self(qualifier: parts.qualifier, number: collectorNumber(number), kind: .collector)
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
        guard let pair = query.wholeMatch(of: #/(?s)(?:(.*\S)\s+)?([0-9]+)([\s\p{P}]+)([0-9]+)/#) else {
            return nil
        }
        let (qualifier, first, separator, second) = (pair.1.map(String.init) ?? "", pair.2, pair.3, pair.4)
        switch game {
        case .pokemon:
            guard separator != "/" else { return nil }
            return Self(qualifier: qualifier, number: "\(first)/\(second)", kind: .shorthand)
        case .onePiece:
            guard first.count <= 2, second.count <= 3 else { return nil }
            let set = String(repeating: "0", count: 2 - first.count) + first
            let card = String(repeating: "0", count: 3 - second.count) + second
            return Self(qualifier: qualifier, number: "OP\(set)-\(card)", kind: .shorthand)
        }
    }
}
