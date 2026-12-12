import Testing

struct PaginationRuleTests {
    @Test(arguments: [
        ("TCGSets", "Color.clear.onScrollVisibilityChange { _ in load() }", 1),
        ("TCGSets", "TCGCollectionList(data: data)", 0),
    ])
    func `Requires shared pagination`(target: String, source: String, count: Int) {
        #expect(architectureDiagnostics(target: target, source: source).count == count)
    }
}
