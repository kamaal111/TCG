import SwiftUI
import TCGClient
import TCGModels

public struct TCGCollectionFilters: View {
    @Bindable private var state: CardListFilterState

    private let sortOptions: [CardListSort]
    private let availableSets: Set<String>
    private let availableIllustrators: Set<String>
    private let availableRarities: Set<String>

    public init(
        state: CardListFilterState,
        sortOptions: [CardListSort],
        availableSets: Set<String>,
        availableIllustrators: Set<String>,
        availableRarities: Set<String>
    ) {
        self.availableRarities = availableRarities
        self.state = state
        self.sortOptions = sortOptions
        self.availableSets = availableSets
        self.availableIllustrators = availableIllustrators
    }

    public var body: some View {
        TCGSortFilterControls(
            summary: [TCGSortFilterControls.gameLabel(state.game)] + filterSummary
                + (state.sort.map { [TCGSortFilterControls.orderSummary($0)] } ?? []),
            controls: [
                .resultOrder(selection: $state.sort, choices: sortOptions, includesDefault: true),
                .allGames(selection: $state.game),
                .illustrators(choices: illustratorChoices, selection: $state.illustrators),
                .rarity(available: availableRarities, selection: $state.rarity),
                .setNames(choices: state.setChoices(availableSets), selection: $state.setNames),
            ]
        )
    }

    private var illustratorChoices: [String] {
        state.game == .onePiece ? [] : state.illustratorChoices(availableIllustrators)
    }

    private var filterSummary: [Text] {
        [TCGSortFilterControls.setSummary(for: state.setNames)]
            + [state.illustrators, state.rarity.labels]
            .compactMap { TCGSortFilterControls.selectedNamesSummary(for: $0) }
    }
}
