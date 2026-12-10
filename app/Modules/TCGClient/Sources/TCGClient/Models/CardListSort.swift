import Foundation

/// Sort values sent to the server, which orders live results before pagination.
public enum CardListSort: String, CaseIterable, Codable, Hashable, Sendable {
    case priceAscending = "price_asc"
    case priceDescending = "price_desc"
    case nameAscending = "name_asc"
    case nameDescending = "name_desc"
    case updatedAtAscending = "updated_at_asc"
    case updatedAtDescending = "updated_at_desc"
    case collectorNumberAscending = "collector_number_asc"
    case collectorNumberDescending = "collector_number_desc"

    public enum Field: Equatable, Sendable {
        case price
        case name
        case collectorNumber
        case updatedAt
    }

    public var field: Field {
        switch self {
        case .priceAscending, .priceDescending: .price
        case .nameAscending, .nameDescending: .name
        case .updatedAtAscending, .updatedAtDescending: .updatedAt
        case .collectorNumberAscending, .collectorNumberDescending: .collectorNumber
        }
    }

    private var isDescending: Bool { rawValue.hasSuffix("_desc") }

    public static let collectionOptions: [Self] = [.priceAscending, .priceDescending, .nameAscending, .nameDescending]

    /// Orders local rows for downloaded collections and in-memory previews.
    public func ordered<Row, ID: Comparable>(
        _ rows: [Row],
        id: (Row) -> ID,
        name: (Row) -> String,
        market: (Row) -> Double?,
        collectorNumber: (Row) -> String,
        updatedAt: (Row) -> Date
    ) -> [Row] {
        switch field {
        case .name:
            return ordered(
                rows,
                id: id,
                key: { Array(name($0).lowercased().utf8) },
                compare: { left, right in
                    guard left != right else { return .orderedSame }
                    return left.lexicographicallyPrecedes(right) ? .orderedAscending : .orderedDescending
                }
            )
        case .price:
            return ordered(rows, id: id, key: market) { left, right in
                guard left != right else { return .orderedSame }
                return left < right ? .orderedAscending : .orderedDescending
            }
        case .updatedAt:
            return ordered(rows, id: id, key: { updatedAt($0) }, compare: { $0.compare($1) })
        case .collectorNumber:
            let locale = Locale(identifier: "en")
            return ordered(
                rows,
                id: id,
                key: collectorNumber,
                compare: { left, right in left.compare(right, options: .numeric, locale: locale) }
            )
        }
    }

    private func ordered<Row, ID: Comparable, Key>(
        _ rows: [Row],
        id: (Row) -> ID,
        key: (Row) -> Key?,
        compare: (Key, Key) -> ComparisonResult
    ) -> [Row] {
        let direction: ComparisonResult = isDescending ? .orderedDescending : .orderedAscending
        return
            rows
            .map { (row: $0, key: key($0)) }
            .sorted { left, right in
                switch (left.key, right.key) {
                case (let a?, let b?):
                    let order = compare(a, b)
                    return order == .orderedSame ? id(left.row) < id(right.row) : order == direction
                case (_?, nil): return true
                case (nil, _?): return false
                case (nil, nil): return id(left.row) < id(right.row)
                }
            }
            .map(\.row)
    }

    /// Reads a cached market quote in the comparison currency for local sorting.
    public static func marketAmount(_ card: PricedCard?, currency: Currency) -> Double? {
        guard let quote = card?.marketEstimate, quote.currency == currency,
            let value = quote.amount, value.isFinite, value >= 0
        else { return nil }
        return value
    }
}
