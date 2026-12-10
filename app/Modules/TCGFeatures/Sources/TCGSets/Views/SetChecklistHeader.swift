import SwiftUI
import TCGClient
import TCGDesignSystem

struct SetChecklistHeader: View {
    let summary: CatalogSetSummary?
    let game: ClientCardGame
    @Binding var filter: CatalogChecklistFilter
    @Binding var order: CardListSort
    let availableRarities: Set<String>
    @Binding var rarity: CardFilterSelection
    let availableIllustrators: Set<String>
    @Binding var illustrators: Set<String>

    var body: some View {
        if let summary {
            SetLogo(url: summary.logo ?? summary.symbol)
                .frame(maxWidth: .infinity)
                .frame(height: 72)
            SetReleaseDateView(date: summary.releaseDate)
            SetProgressView(progress: summary.progress)
        }
        TCGSortFilterControls(
            summary: [
                TCGSortFilterControls.orderSummary(order),
                TCGSortFilterControls.ownershipLabel(filter),
            ],
            controls: [
                .resultOrder(
                    selection: $order,
                    choices: [.collectorNumberAscending, .collectorNumberDescending] + CardListSort.collectionOptions
                ),
                .ownership(selection: $filter),
                .rarity(available: availableRarities, selection: $rarity),
            ],
            options: [.illustrators(game: game, available: availableIllustrators, selection: $illustrators)]
        )
    }
}
