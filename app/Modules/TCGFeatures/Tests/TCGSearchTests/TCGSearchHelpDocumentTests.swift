import Foundation
import Testing

@testable import TCGSearchHelp

@Suite("Search help documents")
struct TCGSearchHelpDocumentTests {
    @Test
    func `All games help shows both formats and explains the Pokémon confirmation`() {
        let help = TCGSearchHelpDocument.markdown(for: .cardSearch(game: nil, mode: .card))
        #expect(help.contains("## All games"))
        #expect(help.contains("sv5m 072/071"))
        #expect(help.contains("Nami OP01-016"))
        #expect(help.contains("confirm the switch to Pokémon"))
    }

    @Test
    func `Card Search documents show examples for the selected game and mode`() {
        let pokemon = TCGSearchHelpDocument.markdown(for: .cardSearch(game: .pokemon, mode: .card))
        #expect(pokemon.contains("Charizard ex 199"))
        #expect(pokemon.contains("246 193"))
        #expect(pokemon.contains("sv5m 072/071"))
        #expect(pokemon.contains("sv5m_ja 72"))
        #expect(pokemon.contains("All matches"))
        #expect(!pokemon.contains("OP09-069"))

        let onePiece = TCGSearchHelpDocument.markdown(for: .cardSearch(game: .onePiece, mode: .card))
        #expect(onePiece.contains("OP09-069"))
        #expect(onePiece.contains("9 69"))
        #expect(onePiece.contains("Nami OP01-016"))
        #expect(!onePiece.contains("246/193"))

        let illustrator = TCGSearchHelpDocument.markdown(for: .cardSearch(game: .pokemon, mode: .illustrator))
        #expect(illustrator.hasPrefix("## Illustrator"))
        #expect(illustrator.contains("Akira Egawa"))
        #expect(illustrator.contains("Languages"))
        #expect(!illustrator.contains("246 193"))
    }

    @Test
    func `Saved card lists reuse names and numbers with guidance for their scope`() {
        let collection = TCGSearchHelpDocument.markdown(for: .collection(game: nil, downloaded: false))
        let wishlist = TCGSearchHelpDocument.markdown(for: .wishlist(game: nil))
        #expect(collection == wishlist)
        #expect(collection.contains("credited illustrator"))
        #expect(collection.contains("English name"))
        #expect(collection.components(separatedBy: "## Card name").count == 2)
        #expect(collection.components(separatedBy: "246 193").count == 2)

        let downloaded = TCGSearchHelpDocument.markdown(for: .collection(game: nil, downloaded: true))
        #expect(downloaded.contains("type the number as printed"))
        #expect(!downloaded.contains("9 69"))
    }

    @Test
    func `Sets and checklists explain the scope of their search`() {
        let sets = TCGSearchHelpDocument.markdown(for: .sets)
        #expect(sets.contains("Set name or code"))
        #expect(sets.contains("op09"))

        let checklist = TCGSearchHelpDocument.markdown(for: .checklist(game: .onePiece))
        #expect(checklist.contains("Search within this set"))
        #expect(checklist.contains("Owned or Missing"))
        #expect(checklist.contains("OP09-069"))
        #expect(!checklist.contains("246/193"))
        #expect(!checklist.contains("Illustrators"))
        let pokemon = TCGSearchHelpDocument.markdown(for: .checklist(game: .pokemon))
        #expect(pokemon.contains("part of an illustrator’s name"))
        #expect(pokemon.contains("**Illustrators**"))
    }

    @Test(arguments: TCGSearchHelpDocument.Section.allCases)
    func `Embedded sections contain valid nonblank Markdown`(section: TCGSearchHelpDocument.Section) throws {
        let markdown = try #require(String(bytes: section.bytes, encoding: .utf8))
        #expect(!markdown.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
    }
}
