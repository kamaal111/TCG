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
                    selection: Binding(get: { order }, set: { order = $0 ?? .collectorNumberAscending }),
                    choices: [.collectorNumberAscending, .collectorNumberDescending] + CardListSort.collectionOptions,
                    includesDefault: false
                ),
                .ownership(selection: $filter),
                .rarity(available: availableRarities, selection: $rarity),
            ]
        )
    }
}
