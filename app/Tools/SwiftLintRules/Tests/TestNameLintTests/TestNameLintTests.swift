import SwiftLintSupport
import Testing

@testable import TestNameLint

struct TestNameLintTests {
    @Test(arguments: [
        ("@Test func loadsCards() {}", 1),
        ("@Testing.Test func loadsCards() async throws {}", 1),
        ("@Test(\"Loads cards\") func loadsCards() {}", 1),
        ("@Test(arguments: [1])\n@MainActor func loads(_ id: Int) {}", 1),
        ("@Test func `Loads cards`() {}", 0),
        ("@Test(arguments: [1]) func `Loads a card`(_ id: Int) {}", 0),
        ("// @Test\nfunc helper() {}", 0),
        ("let example = \"@Test func example() {}\"", 0),
    ])
    func `Requires backticks only on test declarations`(source: String, expected: Int) {
        let diagnostics = SwiftLintCommand.diagnostics(in: source, file: "Example.swift", inspect: TestNameLint.inspect)
        #expect(diagnostics.count == expected)
    }
}
