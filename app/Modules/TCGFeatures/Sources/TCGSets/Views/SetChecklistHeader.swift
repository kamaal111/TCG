import SwiftUI
import TCGClient
import TCGDesignSystem

struct SetChecklistHeader: View {
    let summary: CatalogSetSummary?
    @Binding var filter: CatalogChecklistFilter
    @Binding var order: CatalogChecklistOrder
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
                TCGSortFilterControls.collectorNumberOrderLabel(order),
                TCGSortFilterControls.ownershipLabel(filter),
            ],
            controls: [
                .collectorNumberOrder(selection: $order),
                .ownership(selection: $filter),
                .rarity(available: availableRarities, selection: $rarity),
            ]
        )
    }
}
