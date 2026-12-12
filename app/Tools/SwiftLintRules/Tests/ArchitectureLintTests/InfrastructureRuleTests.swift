import Testing

struct InfrastructureRuleTests {
    @Test(arguments: [
        ("TCGCards", "let client = TCGClient.default()", 1),
        ("TCGCards", "let client = injectedClient", 0),
    ])
    func `Rejects live clients in screens`(target: String, source: String, count: Int) {
        #expect(architectureDiagnostics(target: target, source: source).count == count)
    }
}
