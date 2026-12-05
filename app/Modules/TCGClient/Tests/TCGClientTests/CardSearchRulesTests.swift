import Foundation
import Testing

@testable import TCGClient

struct CardSearchRulesTests {
    private struct SearchCase: Decodable {
        let game: ClientCardGame
        let query: String
        let qualifier: String
        let number: String
        let stored: String
    }

    @Test
    func `Applies the shared card number cases`() throws {
        let url = try #require(Bundle.module.url(forResource: "CardSearchCases", withExtension: "json"))
        let cases = try JSONDecoder().decode([SearchCase].self, from: Data(contentsOf: url))
        #expect(!cases.isEmpty)
        for item in cases {
            let search = try #require(CardNumberSearch(game: item.game, query: item.query), "\(item.query)")
            #expect(search.qualifier == item.qualifier, "\(item.query)")
            #expect(search.matches(item.number), "\(item.query)")
            #expect(search.matches(item.stored), "\(item.query)")
        }
    }
}
