import Testing

struct AnyViewRuleTests {
    @Test(arguments: [
        ("TCGSettings", "let body = AnyView(EmptyView())", 1),
        ("TCGApp", "typealias Content = SwiftUI.AnyView", 1),
        ("TCGCards", "var destination: (() -> AnyView)?", 1),
        ("TCGSettings", "let label = \"AnyView\" // AnyView", 0),
        ("TCGSettings", "struct Container<Content: View> {}", 0),
    ])
    func `Rejects erased views`(target: String, source: String, count: Int) {
        #expect(architectureDiagnostics(target: target, source: source).count == count)
    }
}
