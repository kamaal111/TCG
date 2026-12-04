import SwiftUI
import TCGClient
import TCGDesignSystem

struct SetChecklistHeader: View {
    let summary: CatalogSetSummary?
    @Binding var filter: CatalogChecklistFilter
    @Binding var order: CardListSort
    let availableRarities: Set<String>
    @Binding var rarity: CardFilterSelection

    var body: some View {
        if let summary {
            SetLogo(url: summary.logo ?? summary.symbol)
                .frame(maxWidth: .infinity)
                .frame(height: 72)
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
            ]
        )
    }
}
