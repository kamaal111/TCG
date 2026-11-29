import SwiftUI
import TCGClient
import TCGDesignSystem
import TCGModels

struct TCGSearchFilters: View {
    let game: ClientCardGame
    @Binding var mode: ClientCardSearchMode
    @Binding var languages: Set<ClientCardLanguage>
    @Binding var gameSelection: CardGame

    let availableSetNames: [String]
    @Binding var setNames: Set<String>
    let availableRarities: Set<String>
    @Binding var rarity: CardFilterSelection

    var body: some View {
        TCGSortFilterControls(
            summary: filterSummary,
            controls: [
                .game(selection: $gameSelection),
                .languages(for: game, selection: $languages),
                .rarity(available: availableRarities, selection: $rarity),
                .setNames(choices: availableSetNames, selection: $setNames),
                .searchMode(for: game, selection: $mode),
            ]
        )
    }

    private var filterSummary: [Text] {
        var summary = [
            TCGSortFilterControls.gameLabel(gameSelection),
            TCGSortFilterControls.languageSummary(for: languages, game: game),
        ]
        if game == .pokemon { summary.append(TCGSortFilterControls.searchModeLabel(mode)) }
        if !setNames.isEmpty { summary.append(TCGSortFilterControls.setSummary(for: setNames)) }
        if let rarities = TCGSortFilterControls.selectedNamesSummary(for: rarity.labels) {
            summary.append(rarities)
        }
        return summary
    }
}
