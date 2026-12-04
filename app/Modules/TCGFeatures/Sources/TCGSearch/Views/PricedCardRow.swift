//
//  PricedCardRow.swift
//  TCGFeatures
//

import KamaalUI
import SwiftUI
import TCGCardDetails
import TCGClient
import TCGCurrency
import TCGDesignSystem

struct PricedCardRow: View {
    @Environment(\.tcgCurrency) private var currencyState
    @Environment(\.tcgPricePrivacy) private var pricePrivacy
    let group: CardVariantGroup
    let actions: Actions

    private var card: PricedCard { group.card }

    struct Actions {
        let add: () -> Void
        let showDetails: () -> Void
        let exploreImage: () -> Void
    }

    var body: some View {
        TCGCollectionRowContent(layout: (alignment: .top, spacing: 16)) {
            Button(action: actions.exploreImage) {
                SearchArtworkCollage(urls: group.collageURLs)
            }
            .buttonStyle(.plain)
            .disabled(!group.hasArtwork)
            .accessibilityLabel(Text("Explore image of \(card.name)", bundle: .module))
            .help(Text("Explore image of \(card.name)", bundle: .module))
        } details: {
            VStack(alignment: .trailing, spacing: 8) {
                Button(action: actions.showDetails) {
                    details
                        .ktakeWidthEagerly(alignment: .leading)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(Text("Details for \(card.name)", bundle: .module))
                .accessibilityValue(isOwned ? Text("Owned", bundle: .module) : Text(verbatim: ""))
                .help(Text("Details for \(card.name)", bundle: .module))
                Button(action: actions.add) {
                    Label {
                        Text("Add", bundle: .module)
                    } icon: {
                        Image(systemName: "plus")
                    }
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
                .font(.caption)
                .accessibilityLabel(Text("Add \(card.name) to collection", bundle: .module))
                .help(Text("Add \(card.name) to collection", bundle: .module))
            }
        }
    }

    private var details: some View {
        HStack(alignment: .top, spacing: 16) {
            VStack(alignment: .leading, spacing: 5) {
                HStack(spacing: 5) {
                    Text(card.name).font(.headline)
                    if isOwned {
                        Image(systemName: "checkmark.circle.fill")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .accessibilityHidden(true)
                            .help(Text("Owned", bundle: .module))
                    }
                }
                Text("\(card.rarity ?? card.game.title) • \(card.cardNumber)", bundle: .module)
                    .foregroundStyle(.secondary)
                if group.variants.count > 1 {
                    Text("\(group.variants.count) variants", bundle: .module)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                if pricePrivacy?.hidePrices != true, pricesAreCurrent { marketDetails }
            }
            Spacer(minLength: 12)
            if pricePrivacy?.hidePrices != true {
                VStack(alignment: .trailing, spacing: 8) {
                    if !pricesAreCurrent {
                        ProgressView()
                    } else if let headlineText = card.display?.headlineText {
                        Text(verbatim: headlineText)
                            .font(.title3.weight(.semibold).monospacedDigit())
                            .lineLimit(1)
                            .minimumScaleFactor(0.75)
                    } else {
                        CardHeadlinePrice(card: card)
                    }
                    if pricesAreCurrent, let trend = card.displayMarket?.trend7d?.trend {
                        Label(trend.title, systemImage: trend.systemImage)
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(TrendColor.color(for: trend))
                            .labelStyle(.iconOnly)
                            .accessibilityLabel(trend.title)
                    }
                }
            }
        }
        .contentShape(Rectangle())
    }

    private var isOwned: Bool {
        group.variants.contains { card in
            card.ownedConditionQuantities?.contains { $0.quantity > 0 } == true
        }
    }

    private var pricesAreCurrent: Bool {
        guard let currencyState else { return true }
        return card.display?.preferredCurrency == currencyState.preferredCurrency
    }

    @ViewBuilder
    private var marketDetails: some View {
        if let market = card.displayMarket,
            market.marketText != nil || market.trend7d != nil || market.trend30d != nil
        {
            HStack(spacing: 12) {
                if let amount = market.marketText {
                    CurrencyAmount(
                        amount,
                        currency: market.currency,
                        label: String(localized: "Market", bundle: .module),
                        conversionUnavailable: card.conversionUnavailable
                    )
                }
                if let movement = market.trend7d {
                    Text(
                        "7d \(movement.percentChange / 100, format: .percent.precision(.fractionLength(1)))",
                        bundle: .module
                    )
                }
                if let movement = market.trend30d {
                    Text(
                        "30d \(movement.percentChange / 100, format: .percent.precision(.fractionLength(1)))",
                        bundle: .module
                    )
                }
            }
            .font(.caption.monospacedDigit())
            .foregroundStyle(.secondary)
        }
    }
}

struct CardHeadlinePrice: View {
    let card: PricedCard

    var body: some View {
        if let headline = card.displayHeadline {
            CurrencyAmount(
                headline.amountText,
                currency: headline.currency,
                label: nil,
                conversionUnavailable: card.conversionUnavailable
            )
            .font(.title3.weight(.semibold).monospacedDigit())
            .fixedSize(horizontal: true, vertical: false)
        } else {
            Text("No price", bundle: .module).foregroundStyle(.secondary)
        }
    }
}

private enum TrendColor {
    static func color(for trend: PriceTrend) -> Color {
        switch trend {
        case .up: .green
        case .down: .red
        case .flat: .secondary
        }
    }
}
