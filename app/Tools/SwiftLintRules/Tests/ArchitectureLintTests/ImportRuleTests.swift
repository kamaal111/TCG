import Testing

struct ImportRuleTests {
    @Test(arguments: [
        ("TCGDomain", "import SwiftUI", 1),
        ("TCGContracts", "import TCGDomain", 0),
        ("TCGDesignSystem", "import TCGClient", 1),
        ("TCGSearchCore", "import TCGDesignSystem", 1),
        ("TCGSettings", "import TCGCards", 1),
        ("TCGApp", "import TCGCards", 0),
        ("TCGWishlist", "// import TCGSearch", 0),
    ])
    func `Enforces import boundaries`(target: String, source: String, count: Int) {
        #expect(architectureDiagnostics(target: target, source: source).count == count)
    }
}
