//
//  CardRow.swift
//  TCGFeatures
//
//  Created by Kamaal M Farah on 7/20/26.
//

import KamaalExtensions
import KamaalUI
import SwiftUI
import TCGClient
import TCGCurrency
import TCGDesignSystem

struct CardRow: View {
    @Environment(\.tcgPricePrivacy) private var pricePrivacy
    let cardWithPrice: CardWithPrice
    let showDetails: () -> Void
    let exploreImage: () -> Void

    var body: some View {
        TCGCollectionRowContent {
            Button(action: exploreImage) {
                CardImageView(url: cardWithPrice.imageURL)
            }
            .buttonStyle(.plain)
            .disabled(cardWithPrice.imageURL == nil)
            .accessibilityLabel(Text("Explore image of \(cardWithPrice.card.name)", bundle: .module))
        } details: {
            Button(action: showDetails) {
                details
            }
            .buttonStyle(.plain)
            .accessibilityLabel(Text("Details for \(cardWithPrice.card.name)", bundle: .module))
        }
    }

    private var hasConditionPricing: Bool { cardWithPrice.price?.price?.conditionEstimates != nil }

    private var purchasePriceChangePercent: Double? {
        hasConditionPricing
            ? cardWithPrice.price?.valuation?.purchasePriceChangePercent
            : cardWithPrice.card.purchasePriceChangePercent
    }

    private var details: some View {
        HStack(alignment: .top) {
            VStack(alignment: .leading, spacing: 4) {
                Text(cardWithPrice.card.name).font(.headline)
                Text("\(cardWithPrice.card.setName) • \(cardWithPrice.card.cardNumber)").foregroundStyle(.secondary)
                Text(cardWithPrice.card.game.title)
                    .font(.caption.weight(.semibold))
                    .padding(.horizontal, 8)
                    .padding(.vertical, 3)
                    .background(.tint.opacity(0.12), in: Capsule())
            }
            Spacer()
            VStack(alignment: .trailing, spacing: 6) {
                Text("×\(amountOfCards)")
                    .font(.title3.monospacedDigit())
                if pricePrivacy?.hidePrices != true {
                    CardPriceView(price: cardWithPrice.price)
                    if let change = purchasePriceChangePercent, abs(change) >= 0.005 {
                        VStack(alignment: .trailing, spacing: 2) {
                            Text(
                                change / 100,
                                format: .percent.precision(.fractionLength(0...2)).sign(strategy: .always())
                            )
                            .font(.subheadline.weight(.semibold).monospacedDigit())
                            .foregroundStyle(change > 0 ? .green : .red)
                            if hasConditionPricing {
                                Text("vs. purchase", bundle: .module)
                                    .font(.caption2)
                                    .foregroundStyle(.secondary)
                            } else {
                                Text("vs. purchase · NM market", bundle: .module)
                                    .font(.caption2)
                                    .foregroundStyle(.secondary)
                            }
                        }
                        .accessibilityElement(children: .ignore)
                        .accessibilityLabel(
                            Text(
                                "Total market value changed \(change / 100, format: .percent.precision(.fractionLength(0...2)).sign(strategy: .always())) since purchase",
                                bundle: .module
                            )
                        )
                    }
                }
            }
        }
        .ktakeWidthEagerly()
        .contentShape(Rectangle())
    }

    private var amountOfCards: Int {
        cardWithPrice.card.totalQuantity
    }
}
