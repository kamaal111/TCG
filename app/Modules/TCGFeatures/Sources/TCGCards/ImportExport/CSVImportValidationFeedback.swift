import KamaalExtensions
import TCGCardsCore
import TCGClient
import TCGDomain

enum CSVImportValidationFeedback {
    private enum CollectionField: String {
        case cards
        case purchases
        case printing = "priced_card_id"
    }

    static func rows(for issue: TCGClientValidationIssue, submitted: [CSVImportCard]) -> [CSVImportIssue] {
        let path = issue.path
        guard path.first.flatMap(CollectionField.init(rawValue:)) == .cards else { return [] }
        guard path.count >= 3 else { return [] }
        guard let cardIndex = Int(path[1]) else { return [] }
        guard cardIndex >= 0, let card = submitted.at(cardIndex) else { return [] }

        let rows = card.rows.filter(\.isIncluded)
        let affected: [CSVImportRow]
        let column: CardsCSV.Column
        if CollectionField(rawValue: path[2]) == .purchases {
            guard path.count == 5 else { return [] }
            guard let purchaseIndex = Int(path[3]) else { return [] }
            guard purchaseIndex >= 0, let row = rows.at(purchaseIndex) else { return [] }
            guard let field = CardsCSV.Column(rawValue: path[4]) else { return [] }

            affected = [row]
            column = field == .id ? .purchaseID : field
        } else {
            guard path.count == 3 else { return [] }
            let field =
                CollectionField(rawValue: path[2]) == .printing
                ? .cardNumber : CardsCSV.Column(rawValue: path[2])
            guard let field else { return [] }

            affected = rows
            column = field
        }
        return affected.map { row in
            .init(row: row.id, column: column, value: row[column], explanation: issue.message)
        }
    }
}
