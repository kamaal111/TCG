import SwiftLintSupport
import SwiftSyntax

@main
enum SetterAccessLint {
    static func main() {
        SwiftLintCommand.run(name: "SetterAccessLint", scope: .allFiles, inspect: inspect)
    }

    static func inspect(_ tree: SourceFileSyntax) -> [LintDiagnostic] {
        let visitor = SetterAccessVisitor(viewMode: .sourceAccurate)
        visitor.walk(tree)
        return visitor.diagnostics
    }
}

private final class SetterAccessVisitor: SyntaxVisitor {
    private(set) var diagnostics: [LintDiagnostic] = []

    override func visit(_ node: DeclModifierSyntax) -> SyntaxVisitorContinueKind {
        if node.detail?.detail.text == "set", node.name.text != "private" {
            diagnostics.append(
                LintDiagnostic(
                    position: node.name.positionAfterSkippingLeadingTrivia,
                    message: "Use private(set) for explicit setter access. [private_setter_access]"
                )
            )
        }

        return .visitChildren
    }
}
