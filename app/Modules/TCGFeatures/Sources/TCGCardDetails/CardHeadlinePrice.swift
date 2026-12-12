import KamaalUI
import SwiftUI
import TCGClient
import TCGDesignSystem
import TCGPreferences

package struct CardHeadlinePrice: View {
    let card: PricedCard

    package init(card: PricedCard) { self.card = card }

    package var body: some View {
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
