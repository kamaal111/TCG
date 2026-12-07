//
//  CardPriceView.swift
//  TCGFeatures
//
//  Created by Kamaal M Farah on 7/20/26.
//

import SwiftUI
import TCGClient
import TCGPreferences

struct CardPriceView: View {
    @Environment(\.tcgPreferences) private var preferences
    let price: OwnedCardPrice?

    var body: some View {
        if Self.isAwaitingCurrency(price, target: preferences?.preferredCurrency) {
            ProgressView()
        } else if let valuation = price?.valuation {
            VStack(alignment: .trailing, spacing: 2) {
                CurrencyAmount(
                    valuation.amountText,
                    currency: valuation.currency,
                    label: nil,
                    conversionUnavailable: valuation.conversionUnavailable
                )
                .font(.subheadline.weight(.semibold).monospacedDigit())
                Group {
                    if valuation.estimated {
                        Text("Estimated total", bundle: .module)
                    } else {
                        Text("Total", bundle: .module)
                    }
                }
                .font(.caption2)
                .foregroundStyle(.secondary)
            }
        } else if let headline = Self.headline(for: price) {
            CurrencyAmount(
                headline.amountText,
                currency: headline.currency,
                label: nil,
                conversionUnavailable: price?.price?.conversionUnavailable ?? false
            )
            .font(.subheadline.weight(.semibold).monospacedDigit())
        } else if price?.status == .unavailable {
            Label {
                Text("Couldn’t load price", bundle: .module)
            } icon: {
                Image(systemName: "exclamationmark.triangle")
            }
            .font(.subheadline)
            .foregroundStyle(.orange)
            .fixedSize(horizontal: false, vertical: true)
        } else if price?.status == .priced {
            Text("Total unavailable", bundle: .module)
                .font(.subheadline)
                .foregroundStyle(.secondary)
        } else {
            Text(price?.status == .noPrice ? "No price" : "—")
                .font(.subheadline)
                .foregroundStyle(.secondary)
        }
    }

    static func showsMarketAmount(_ price: OwnedCardPrice?, target: Currency?) -> Bool {
        !isAwaitingCurrency(price, target: target) && (price?.valuation != nil || headline(for: price) != nil)
    }

    private static func isAwaitingCurrency(_ price: OwnedCardPrice?, target: Currency?) -> Bool {
        guard let target, let card = price?.price else { return false }

        return card.display?.preferredCurrency != target && (card.conditionEstimates == nil || card.display != nil)
    }

    private static func headline(for price: OwnedCardPrice?) -> PriceHeadline? {
        guard price?.status == .priced, price?.price?.conditionEstimates == nil else { return nil }

        return price?.price?.displayHeadline
    }
}
