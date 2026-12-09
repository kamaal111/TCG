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
    @Environment(\.tcgCurrency) private var currencyState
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
            .accessibilityValue(Text(verbatim: cardWithPrice.card.tags.map(\.name).formatted(.list(type: .and))))
        }
    }

    private var hasConditionPricing: Bool { cardWithPrice.price?.price?.conditionEstimates != nil }

    private var purchasePriceChangePercent: Double? {
        hasConditionPricing
            ? cardWithPrice.price?.valuation?.purchasePriceChangePercent
            : cardWithPrice.card.purchasePriceChangePercent
    }

    private var showsMarketAmount: Bool {
        CardPriceView.showsMarketAmount(cardWithPrice.price, target: currencyState?.preferredCurrency)
    }

    private var details: some View {
        HStack(alignment: .top) {
            VStack(alignment: .leading, spacing: 4) {
                Text(cardWithPrice.card.name).font(.headline)
                Text("\(cardWithPrice.card.setName) • \(cardWithPrice.card.cardNumber)").foregroundStyle(.secondary)
                if cardWithPrice.card.tags.isEmpty {
                    gameChip
                } else {
                    CardRowChipLayout {
                        gameChip
                        ForEach(cardWithPrice.card.tags) { tag in
                            CardTagChip(name: tag.name, colorHex: tag.colorHex, size: .compact)
                        }
                    }
                }
            }
            Spacer()
            VStack(alignment: .trailing, spacing: 6) {
                Text("×\(amountOfCards)")
                    .font(.title3.monospacedDigit())
                if pricePrivacy?.hidePrices != true {
                    if !showsMarketAmount,
                        let cost = PurchaseCost(
                            purchases: cardWithPrice.card.purchases,
                            currency: currencyState?.preferredCurrency ?? cardWithPrice.card.displayCurrency,
                            rates: currencyState?.rates
                        )
                    {
                        purchaseTotal(cost)
                    } else {
                        CardPriceView(price: cardWithPrice.price)
                    }
                    if showsMarketAmount, let change = purchasePriceChangePercent, abs(change) >= 0.005 {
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

    private func purchaseTotal(_ cost: PurchaseCost) -> some View {
        VStack(alignment: .trailing, spacing: 2) {
            ForEach(cost.amounts) { amount in
                CurrencyAmount(amount.value, currency: amount.currency, label: nil, conversionUnavailable: false)
                    .font(.subheadline.weight(.semibold).monospacedDigit())
            }
            Group {
                if cost.isPartial {
                    Text("Known purchase costs", bundle: .module)
                } else {
                    Text("Purchase total", bundle: .module)
                }
                if cost.conversionUnavailable {
                    Text("Conversion unavailable", bundle: .module)
                }
            }
            .font(.caption2)
            .foregroundStyle(.secondary)
        }
        .accessibilityElement(children: .combine)
    }

    private var gameChip: some View {
        TCGChip(Text(cardWithPrice.card.game.title), size: .compact, appearance: .tint)
    }
}

private struct CardRowChipLayout: Layout {
    private let spacing: CGFloat = 4

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let frames = frames(for: subviews, availableWidth: proposal.width)
        return CGSize(width: frames.map(\.maxX).max() ?? 0, height: frames.map(\.maxY).max() ?? 0)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        for (subview, frame) in zip(subviews, frames(for: subviews, availableWidth: bounds.width)) {
            subview.place(
                at: CGPoint(x: bounds.minX + frame.minX, y: bounds.minY + frame.minY),
                anchor: .topLeading,
                proposal: ProposedViewSize(frame.size)
            )
        }
    }

    private func frames(for subviews: Subviews, availableWidth: CGFloat?) -> [CGRect] {
        var x: CGFloat = 0
        var y: CGFloat = 0
        var rowHeight: CGFloat = 0
        return subviews.map { subview in
            let size = subview.sizeThatFits(ProposedViewSize(width: availableWidth, height: nil))
            if let availableWidth, x > 0, x + size.width > availableWidth {
                x = 0
                y += rowHeight + spacing
                rowHeight = 0
            }
            let frame = CGRect(origin: CGPoint(x: x, y: y), size: size)
            x += size.width + spacing
            rowHeight = max(rowHeight, size.height)
            return frame
        }
    }
}
