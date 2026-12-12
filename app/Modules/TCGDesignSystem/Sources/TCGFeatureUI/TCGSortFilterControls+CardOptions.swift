import SwiftUI
import TCGClient
import TCGDesignSystem
import TCGModels

@MainActor
extension TCGSortFilterControls.Control {
    public static func game(selection: Binding<CardGame>) -> Self {
        gameControl(selection: selection, choices: CardGame.allCases, isFiltering: false, cardGame: Optional.some)
    }

    public static func allGames(selection: Binding<CardGame?>) -> Self {
        gameControl(
            selection: selection,
            choices: [nil] + CardGame.allCases.map(Optional.some),
            isFiltering: selection.wrappedValue != nil
        ) { $0 }
    }

    private static func gameControl<Value: Hashable>(
        selection: Binding<Value>,
        choices: [Value],
        isFiltering: Bool,
        cardGame: @escaping (Value) -> CardGame?
    ) -> Self {
        .single(
            id: "game",
            title: Text("Game", bundle: .module),
            choices: choices,
            selection: selection,
            isFiltering: isFiltering
        ) { TCGSortFilterControls.gameLabel(cardGame($0)) }
    }

    public static func languages(for game: ClientCardGame?, selection: Binding<Set<ClientCardLanguage>>) -> Self {
        languagePicker(
            title: game == nil ? Text("Languages (Pokémon only)", bundle: .module) : Text("Languages", bundle: .module),
            choices: ClientCardLanguage.supported(for: game ?? .pokemon),
            selection: selection,
            clearLabel: nil,
            isFiltering: !ClientCardLanguage.normalized(selection.wrappedValue, for: game).isEmpty
        )
    }

    static func languagePicker(
        title: Text,
        choices: [ClientCardLanguage],
        selection: Binding<Set<ClientCardLanguage>>,
        clearLabel: Text?,
        isFiltering: Bool
    ) -> Self {
        .multiple(
            id: "language",
            title: title,
            choices: choices,
            selection: selection,
            clearLabel: clearLabel,
            isFiltering: isFiltering,
            label: TCGSortFilterControls.languageLabel
        )
    }

    public static func searchMode(for game: ClientCardGame?, selection: Binding<ClientCardSearchMode>) -> Self {
        .single(
            id: "search-mode",
            title: Text("Search by", bundle: .module),
            choices: game == .onePiece ? [] : [.card, .illustrator],
            selection: selection,
            isFiltering: selection.wrappedValue == .illustrator,
            label: { mode in
                game == nil && mode == .illustrator
                    ? Text("Illustrator (Pokémon only)", bundle: .module)
                    : TCGSortFilterControls.searchModeLabel(mode)
            }
        )
    }

    public static func resultOrder(
        selection: Binding<CardListSort>,
        choices: [CardListSort]
    ) -> Self {
        .single(
            id: "result-order",
            title: Text("Sort by", bundle: .module),
            choices: choices,
            selection: selection,
            isFiltering: false,
            label: { TCGSortFilterControls.orderLabel($0) }
        )
    }

    public static func ownership(selection: Binding<CatalogChecklistFilter>) -> Self {
        .single(
            id: "ownership",
            title: Text("Ownership", bundle: .module),
            choices: CatalogChecklistFilter.allCases,
            selection: selection,
            isFiltering: selection.wrappedValue != .all,
            label: TCGSortFilterControls.ownershipLabel
        )
    }

    public static func rarity(available: Set<String>, selection: Binding<CardFilterSelection>) -> Self {
        .multiple(
            id: "rarity",
            title: Text("Rarity", bundle: .module),
            choices: selection.wrappedValue.choices(in: available),
            selection: selection.labels,
            clearLabel: nil,
            isFiltering: !selection.wrappedValue.labels.isEmpty
        ) { Text(verbatim: $0) }
    }

    public static func setNames(
        choices: [String],
        selection: Binding<Set<String>>
    ) -> Self {
        .multiple(
            id: "set-name",
            title: Text("Set name", bundle: .module),
            choices: choices,
            selection: selection,
            clearLabel: Text("All sets", bundle: .module),
            isFiltering: !selection.wrappedValue.isEmpty
        ) { Text(verbatim: $0) }
    }
}

extension TCGSortFilterControls {
    static var collectionSortFields: [SortField] {
        [
            .init(key: "price", ascending: orderLabel(.priceAscending), descending: orderLabel(.priceDescending)),
            .init(key: "name", ascending: orderLabel(.nameAscending), descending: orderLabel(.nameDescending)),
        ]
    }

    static var ownedCardSortField: SortField {
        .init(
            key: "updated_at",
            ascending: orderLabel(.updatedAtAscending),
            descending: orderLabel(.updatedAtDescending)
        )
    }

    public static func orderSummary(_ order: CardListSort) -> Text {
        switch order {
        case .collectorNumberAscending: Text("Lowest first", bundle: .module)
        case .collectorNumberDescending: Text("Highest first", bundle: .module)
        default: orderLabel(order)
        }
    }

    static func orderLabel(_ order: CardListSort?) -> Text {
        switch order {
        case nil: Text("Default", bundle: .module)
        case .collectorNumberAscending: Text("Collector number: Lowest first", bundle: .module)
        case .collectorNumberDescending: Text("Collector number: Highest first", bundle: .module)
        case .priceAscending: Text("Price: Low to high", bundle: .module)
        case .priceDescending: Text("Price: High to low", bundle: .module)
        case .updatedAtAscending: Text("Last updated: Oldest first", bundle: .module)
        case .updatedAtDescending: Text("Last updated: Newest first", bundle: .module)
        case .nameAscending: Text("Name: A–Z", bundle: .module)
        case .nameDescending: Text("Name: Z–A", bundle: .module)
        }
    }

    public static func gameLabel(_ game: CardGame?) -> Text {
        guard let game else { return Text("All games", bundle: .module) }
        return Text(verbatim: game.title)
    }

    public static func searchModeLabel(_ mode: ClientCardSearchMode) -> Text {
        switch mode {
        case .card, .all: Text("All matches", bundle: .module)
        case .illustrator: Text("Illustrator", bundle: .module)
        }
    }

    public static func languageSummary(for selection: Set<ClientCardLanguage>, game: ClientCardGame) -> Text {
        let selected = ClientCardLanguage.normalized(selection, for: game)
        guard let language = selected.first else { return Text("All languages", bundle: .module) }
        return languageLabel(language)
    }

    public static func languageLabel(_ language: ClientCardLanguage) -> Text {
        switch language {
        case .english: Text("English", bundle: .module)
        case .japanese: Text("Japanese", bundle: .module)
        default:
            Text(verbatim: Locale.current.localizedString(forIdentifier: language.rawValue) ?? language.rawValue)
        }
    }

    public static func ownershipLabel(_ filter: CatalogChecklistFilter) -> Text {
        switch filter {
        case .all: Text("All", bundle: .module)
        case .missing: Text("Missing", bundle: .module)
        case .owned: Text("Owned", bundle: .module)
        }
    }

    public static func selectedNamesSummary(for selection: Set<String>) -> Text? {
        guard !selection.isEmpty else { return nil }
        return Text(verbatim: selection.sorted().joined(separator: ", "))
    }

    public static func setSummary(for selection: Set<String>) -> Text {
        guard let name = selection.sorted().first else { return Text("All sets", bundle: .module) }
        guard selection.count > 1 else { return Text(verbatim: name) }
        return Text("\(selection.count) sets", bundle: .module)
    }
}
