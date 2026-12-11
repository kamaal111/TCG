import Foundation

@main
enum EmbedCardSearchRules {
    private enum BuildError: Error {
        case invalidArguments
        case unsupportedVersion(Int)
    }

    static func main() throws {
        let arguments = CommandLine.arguments
        guard arguments.count == 2 else { throw BuildError.invalidArguments }
        let output = URL(filePath: arguments[1])
        let rules = try JSONDecoder().decode(Rules.self, from: Data(PackageResources.card_search_rules_json))
        guard rules.version == 1 else { throw BuildError.unsupportedVersion(rules.version) }
        let decoder = JSONDecoder()
        let languages = try decoder.decode([String: [String]].self, from: Data(PackageResources.card_languages_json))
        let entries =
            languages
            .sorted { $0.key < $1.key }
            .map { "\(String(reflecting: $0.key)): \(String(reflecting: $0.value))" }
            .joined(separator: ", ")
        let source =
            rules.swiftSource + """

                enum ConfiguredCardLanguages {
                    static let byGame: [String: [String]] = [\(entries)]
                }

                """
        try source.write(to: output, atomically: true, encoding: .utf8)
    }
}

private struct Rules: Decodable {
    enum Rule: String, Decodable {
        case pair
        case printed
        case collector
    }

    struct Pokemon: Decodable {
        struct Pair: Decodable {
            let separator: String
        }

        let markedRules: [Rule]
        let collector: String
        let printed: String
        let promo: String
        let setCode: String
        let pair: Pair
        let promoExpansions: [String: String]
    }

    struct OnePiece: Decodable {
        struct Pair: Decodable {
            let prefix: String
            let setWidth: Int
            let cardWidth: Int
            let separator: String
        }

        let markedRules: [Rule]
        let printed: String
        let pair: Pair
    }

    let version: Int
    let marker: String
    let numberPair: String
    let pokemon: Pokemon
    let onePiece: OnePiece

    var swiftSource: String {
        let marked = #"(?s)(?:(.*\S)\s+)?"# + marker + "(.+)"
        let pair = #"(?s)(?:(.*\S)\s+)?"# + numberPair
        let promos = pokemon.promoExpansions.sorted { $0.key < $1.key }
            .map { "\(String(reflecting: $0.key)): \(String(reflecting: $0.value))" }
            .joined(separator: ", ")
        return """
            // Generated from the shared card search rules.
            enum CardSearchRules {
                enum Rule { case pair, printed, collector }
                static var marked: Regex<(Substring, Substring?, Substring)> { #/\(marked)/# }
                static var pair: Regex<(Substring, Substring?, Substring, Substring, Substring)> { #/\(pair)/# }
                static var pokemonCollector: Regex<Substring> { #/\(pokemon.collector)/# }
                static var pokemonPrinted: Regex<Substring> { #/\(pokemon.printed)/# }
                static var pokemonPromo: Regex<(Substring, Substring, Substring)> { #/\(pokemon.promo)/# }
                static var pokemonSetCode: Regex<Substring> { #/\(pokemon.setCode)/# }
                static let pokemonPairSeparator = \(String(reflecting: pokemon.pair.separator))
                static let pokemonMarked: [Rule] = [\(Self.ruleNames(pokemon.markedRules))]
                static let pokemonPromoExpansions: [String: String] = [\(promos)]
                static var onePiecePrinted: Regex<Substring> { #/\(onePiece.printed)/# }
                static let onePieceMarked: [Rule] = [\(Self.ruleNames(onePiece.markedRules))]
                static let onePiecePairPrefix = \(String(reflecting: onePiece.pair.prefix))
                static let onePieceSetWidth = \(onePiece.pair.setWidth)
                static let onePieceCardWidth = \(onePiece.pair.cardWidth)
                static let onePiecePairSeparator = \(String(reflecting: onePiece.pair.separator))
            }

            """
    }

    private static func ruleNames(_ rules: [Rule]) -> String {
        rules.map { ".\($0.rawValue)" }.joined(separator: ", ")
    }
}
