import SwiftUI
import TCGClient
import TCGDesignSystem
import TCGFeatureUI
import TCGModels

struct TCGSearchFilters: View {
    let game: ClientCardGame?
    @Binding var mode: ClientCardSearchMode
    @Binding var languages: Set<ClientCardLanguage>
    @Binding var gameSelection: CardGame?

    let availableSetNames: [String]
    @Binding var setNames: Set<String>
    let availableRarities: Set<String>
    @Binding var rarity: CardFilterSelection

    var body: some View {
        TCGSortFilterControls(
            summary: filterSummary,
            controls: filterControls
        )
    }

    private var showsLanguageFilter: Bool {
        ClientCardLanguage.supported(for: game ?? .pokemon).count > 1
    }

    private var filterControls: [TCGSortFilterControls.Control] {
        let languageControls: [TCGSortFilterControls.Control] =
            showsLanguageFilter
            ? [.languages(for: game, selection: $languages)] : []
        return [.allGames(selection: $gameSelection)] + languageControls + [
            .rarity(available: availableRarities, selection: $rarity),
            .setNames(choices: availableSetNames, selection: $setNames),
            .searchMode(for: game, selection: $mode),
        ]
    }

    private var filterSummary: [Text] {
        var summary = [TCGSortFilterControls.gameLabel(gameSelection)]
        if let game, showsLanguageFilter {
            summary.append(TCGSortFilterControls.languageSummary(for: languages, game: game))
        }
        if game == .pokemon { summary.append(TCGSortFilterControls.searchModeLabel(mode)) }
        if !setNames.isEmpty { summary.append(TCGSortFilterControls.setSummary(for: setNames)) }
        if let rarities = TCGSortFilterControls.selectedNamesSummary(for: rarity.labels) {
            summary.append(rarities)
        }
        return summary
    }
}
