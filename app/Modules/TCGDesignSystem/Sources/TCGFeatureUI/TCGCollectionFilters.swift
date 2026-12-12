import SwiftUI
import TCGClient
import TCGDesignSystem
import TCGModels

public struct TCGCollectionFilters: View {
    @Bindable private var state: CardListFilterState

    private let availableSets: Set<String>
    private let availableIllustrators: Set<String>
    private let availableRarities: Set<String>
    private let tagName: String?
    private let includesUpdateSort: Bool
    private let includesLanguages: Bool
    private let tagControl: TCGSortFilterControls.Control?

    public init(
        state: CardListFilterState,
        availableSets: Set<String>,
        availableIllustrators: Set<String>,
        availableRarities: Set<String>,
        tagName: String?,
        tagControl: TCGSortFilterControls.Control?,
        includesUpdateSort: Bool,
        includesLanguages: Bool
    ) {
        self.availableRarities = availableRarities
        self.tagName = tagName
        self.tagControl = tagControl
        self.includesUpdateSort = includesUpdateSort
        self.includesLanguages = includesLanguages
        self.state = state
        self.availableSets = availableSets
        self.availableIllustrators = availableIllustrators
    }

    public var body: some View {
        TCGSortFilterControls(
            summary: summary,
            controls: [sortOption.control, .allGames(selection: $state.game)]
                + filterOptions.map(\.control) + [setNamesOption.control] + [tagControl].compactMap { $0 }
        )
    }

    private var sortOption: TCGSortFilterControls.ListOption {
        .sort(
            TCGSortFilterControls.collectionSortFields
                + (includesUpdateSort ? [TCGSortFilterControls.ownedCardSortField] : []),
            title: Text("Sort by", bundle: .module),
            defaultLabel: TCGSortFilterControls.orderLabel(nil),
            selection: $state.options
        )
    }

    private var setNamesOption: TCGSortFilterControls.ListOption {
        .choices(
            CardListFilterState.setNamesKey,
            title: Text("Set name", bundle: .module),
            available: state.setChoices(availableSets),
            clearLabel: Text("All sets", bundle: .module),
            selection: $state.options
        )
    }

    private var filterOptions: [TCGSortFilterControls.ListOption] {
        [
            .illustrators(
                game: state.game?.clientGame,
                available: availableIllustrators,
                selection: $state.illustrators
            ),
            .choices(
                CardListFilterState.rarityKey,
                title: Text("Rarity", bundle: .module),
                available: state.rarity.choices(in: availableRarities),
                clearLabel: nil,
                selection: $state.options
            ),
        ]
            + [
                includesLanguages
                    ? .languages(
                        for: state.game?.clientGame,
                        selection: Binding(
                            get: { state.options[ClientCardLanguage.selectionKey] },
                            set: { state.options[ClientCardLanguage.selectionKey] = $0 }
                        )
                    ) : nil
            ].compactMap { $0 }
    }

    private var summary: [Text] {
        [
            TCGSortFilterControls.gameLabel(state.game),
            TCGSortFilterControls.setSummary(for: state.setNames),
        ] + filterOptions.compactMap(\.summary)
            + [tagName.map { Text(verbatim: $0) }, sortOption.summary]
            .compactMap { $0 }
    }

}
