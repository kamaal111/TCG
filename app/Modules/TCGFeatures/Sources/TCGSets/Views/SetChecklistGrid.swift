import SwiftUI
import TCGCardDetails
import TCGClient
import TCGDesignSystem
import TCGFeatureUI

struct SetChecklistGrid: View {
    @Environment(\.dynamicTypeSize) private var typeSize
    let cards: [CatalogSetCard]
    let onSelect: (CatalogSetCard) -> Void

    var body: some View {
        LazyVGrid(
            columns: [
                GridItem(.adaptive(minimum: typeSize.isAccessibilitySize ? 145 : 105), spacing: 12, alignment: .top)
            ],
            spacing: 16
        ) {
            ForEach(cards) { card in
                Button {
                    onSelect(card)
                } label: {
                    VStack(alignment: .leading, spacing: 4) {
                        artwork(for: card)
                        Text(card.name)
                            .font(.caption)
                            .lineLimit(2)
                        Text(card.printedNumber)
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                        if let printing = card.printing {
                            variantLabel(for: printing)
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                .buttonStyle(.plain)
                .accessibilityElement(children: .combine)
                .accessibilityValue(TCGSortFilterControls.ownershipLabel(card.owned ? .owned : .missing))
            }
        }
    }

    @ViewBuilder
    private func variantLabel(for printing: CatalogSetCard.Printing) -> some View {
        if let name = printing.variantName {
            CardVariantLabel(name: name)
        } else if let index = printing.variantIndex {
            Text("Variant \(index)", bundle: .module)
        }
    }

    private func artwork(for card: CatalogSetCard) -> some View {
        ChecklistCardArtwork(imageURL: card.imageURL, owned: card.owned)
    }
}
