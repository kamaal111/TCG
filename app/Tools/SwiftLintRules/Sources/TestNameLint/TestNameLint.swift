import SwiftLintSupport
import SwiftSyntax

@main
enum TestNameLint {
    static func main() {
        SwiftLintCommand.run(name: "TestNameLint", scope: .allFiles, inspect: inspect)
    }

    static func inspect(_ tree: SourceFileSyntax) -> [LintDiagnostic] {
        let visitor = TestNameVisitor(viewMode: .sourceAccurate)
        visitor.walk(tree)
        return visitor.diagnostics
    }
}

private final class TestNameVisitor: SyntaxVisitor {
    private(set) var diagnostics: [LintDiagnostic] = []

    override func visit(_ node: FunctionDeclSyntax) -> SyntaxVisitorContinueKind {
        let isTest = node.attributes.contains { element in
            guard let attribute = element.as(AttributeSyntax.self) else { return false }
            return attribute.attributeName.lastToken(viewMode: .sourceAccurate)?.text == "Test"
        }
        if isTest && !node.name.text.hasPrefix("`") {
            diagnostics.append(
                LintDiagnostic(
                    position: node.name.positionAfterSkippingLeadingTrivia,
                    message: "Enclose the @Test function name in backticks. [test_name_backticks]"
                )
            )
        }
        return .visitChildren
    }
}
