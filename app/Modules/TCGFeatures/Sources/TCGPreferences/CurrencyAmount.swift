import SwiftUI
import TCGClient

public struct CurrencyAmount: View {
    private let amount: Text
    private let marketAmount: Text?
    private let source: Currency
    private let label: String?
    private let conversionUnavailable: Bool

    public init(_ amount: Decimal, currency: Currency, label: String?, conversionUnavailable: Bool) {
        self.init(
            Text(amount, format: .currency(code: currency.rawValue)),
            marketAmount: nil,
            currency: currency,
            label: label,
            conversionUnavailable: conversionUnavailable
        )
    }

    package init(_ amount: String, currency: Currency, label: String?, conversionUnavailable: Bool) {
        self.init(
            Text(verbatim: amount),
            marketAmount: nil,
            currency: currency,
            label: label,
            conversionUnavailable: conversionUnavailable
        )
    }

    package init(low: String, market: String, currency: Currency, conversionUnavailable: Bool) {
        self.init(
            Text(verbatim: low),
            marketAmount: Text(verbatim: market),
            currency: currency,
            label: nil,
            conversionUnavailable: conversionUnavailable
        )
    }

    private init(_ amount: Text, marketAmount: Text?, currency: Currency, label: String?, conversionUnavailable: Bool) {
        self.amount = amount
        self.marketAmount = marketAmount
        source = currency
        self.label = label
        self.conversionUnavailable = conversionUnavailable
    }

    public var body: some View {
        if conversionUnavailable {
            VStack(alignment: .trailing, spacing: 2) {
                amountLine
                Text("Conversion unavailable", bundle: .module).font(.caption2).foregroundStyle(.secondary)
            }
        } else {
            amountLine
        }
    }

    @ViewBuilder
    private var amountLine: some View {
        let low = amount
        if let market = marketAmount {
            let range = Text("\(low) - \(market)", bundle: .module)
            let visibleAmount =
                conversionUnavailable ? Text("\(range) (\(source.rawValue))", bundle: .module) : range
            visibleAmount
                .lineLimit(1)
                .minimumScaleFactor(0.75)
                .accessibilityLabel(
                    Text("Low \(low), market \(market)", bundle: .module)
                )
        } else if conversionUnavailable {
            if let label {
                Text(
                    "\(label) \(low) (\(source.rawValue))",
                    bundle: .module
                )
            } else {
                Text("\(low) (\(source.rawValue))", bundle: .module)
            }
        } else if let label {
            Text("\(label) \(low)", bundle: .module)
        } else {
            low
        }
    }

}
