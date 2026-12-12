import TCGClient

package enum TCGSearchHelpContext {
    case cardSearch(game: ClientCardGame?, mode: ClientCardSearchMode)
    case collection(game: ClientCardGame?, downloaded: Bool)
    case wishlist(game: ClientCardGame?)
    case sets
    case checklist(game: ClientCardGame)
}

package enum TCGSearchHelpDocument {
    enum Section: CaseIterable {
        case allGames
        case cardName
        case checklist
        case checklistIllustrators
        case englishNames
        case illustrator
        case languages
        case nameAndNumber
        case onePieceNumber
        case onePiecePricing
        case pokemonNumber
        case pokemonPricing
        case pricingFilters
        case printedNumber
        case savedFields
        case savedFilters
        case sets

        var bytes: [UInt8] {
            switch self {
            case .allGames: PackageResources.all_games_md
            case .cardName: PackageResources.card_name_md
            case .checklist: PackageResources.checklist_md
            case .checklistIllustrators: PackageResources.checklist_illustrators_md
            case .englishNames: PackageResources.english_names_md
            case .illustrator: PackageResources.illustrator_md
            case .languages: PackageResources.languages_md
            case .nameAndNumber: PackageResources.name_and_number_md
            case .onePieceNumber: PackageResources.one_piece_number_md
            case .onePiecePricing: PackageResources.one_piece_pricing_md
            case .pokemonNumber: PackageResources.pokemon_number_md
            case .pokemonPricing: PackageResources.pokemon_pricing_md
            case .pricingFilters: PackageResources.pricing_filters_md
            case .printedNumber: PackageResources.printed_number_md
            case .savedFields: PackageResources.saved_fields_md
            case .savedFilters: PackageResources.saved_filters_md
            case .sets: PackageResources.sets_md
            }
        }
    }

    package static func markdown(for context: TCGSearchHelpContext) -> String {
        sections(for: context).map { String(decoding: $0.bytes, as: UTF8.self) }.joined(separator: "\n\n")
    }

    private static func sections(for context: TCGSearchHelpContext) -> [Section] {
        switch context {
        case .cardSearch(game: .pokemon, mode: .illustrator):
            [.illustrator, .languages]
        case .cardSearch(game: .pokemon, mode: .card), .cardSearch(game: .pokemon, mode: .all):
            [
                .cardName,
                .englishNames,
                .pokemonNumber,
                .nameAndNumber,
                .pokemonPricing,
                .illustrator,
                .languages,
                .pricingFilters,
            ]
        case .cardSearch(game: .onePiece, mode: _):
            [.cardName, .onePieceNumber, .nameAndNumber, .onePiecePricing, .pricingFilters]
        case .cardSearch(game: nil, mode: _):
            [
                .allGames,
                .cardName,
                .englishNames,
                .pokemonNumber,
                .onePieceNumber,
                .nameAndNumber,
                .pokemonPricing,
                .onePiecePricing,
                .illustrator,
                .pricingFilters,
            ]
        case .collection(let game, let downloaded):
            savedFields(for: game) + (downloaded ? [.printedNumber] : numberSections(for: game))
                + [.savedFilters]
        case .wishlist(let game):
            savedFields(for: game) + numberSections(for: game) + [.savedFilters]
        case .sets:
            [.sets]
        case .checklist(let game):
            [.checklist, .cardName] + numberSections(for: game) + (game == .pokemon ? [.checklistIllustrators] : [])

        }
    }

    private static func savedFields(for game: ClientCardGame?) -> [Section] {
        switch game {
        case .pokemon, nil: [.cardName, .englishNames, .savedFields]
        case .onePiece: [.cardName, .savedFields]
        }
    }

    private static func numberSections(for game: ClientCardGame?) -> [Section] {
        switch game {
        case .pokemon: [.pokemonNumber]
        case .onePiece: [.onePieceNumber]
        case nil: [.pokemonNumber, .onePieceNumber]
        }
    }
}
