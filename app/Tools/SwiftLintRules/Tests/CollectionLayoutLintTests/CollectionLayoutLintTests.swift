import SwiftLintSupport
import Testing

@testable import CollectionLayoutLint

struct CollectionLayoutLintTests {
    @Test(arguments: [
        ("[1, 2, 3]", 0),
        ("[1: 2, 3: 4]", 0),
        ("[\n1,\n2, 3,\n]", 1),
        ("[1: 2, 3: 4,\n5: 6]", 1),
        ("[\n1, 2, 3\n]", 2),
        ("[\n1, // two, three\n2,\n]", 0),
        ("[\n1: [1, 2],\n2: [3, 4],\n]", 0),
        ("[\n[1,\n2], [3, 4],\n]", 1),
        ("[\n1: [\n2, 3\n],\n]", 1),
        ("[\nmake(1, 2),\nmake(3, 4),\n]", 0),
        ("[\n1: make(\n2, 3\n),\n4: 5,\n]", 0),
        ("[\n1, /* comment */ 2\n]", 1),
    ])
    func `Separates sibling elements in multiline literals`(literal: String, expected: Int) {
        let diagnostics = SwiftLintCommand.diagnostics(
            in: "let value = " + literal,
            file: "Example.swift",
            inspect: CollectionLayoutLint.inspect
        )
        #expect(diagnostics.count == expected)
    }
}
