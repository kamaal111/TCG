import SwiftLintSupport
import SwiftSyntax

@main
enum DefaultArgumentLint {
    static func main() {
        SwiftLintCommand.run(name: "DefaultArgumentLint", scope: .allFiles, inspect: inspect)
    }

    static func inspect(_ tree: SourceFileSyntax) -> [LintDiagnostic] {
        let visitor = DefaultArgumentVisitor(viewMode: .sourceAccurate)
        visitor.walk(tree)
        return visitor.diagnostics
    }
}

private final class DefaultArgumentVisitor: SyntaxVisitor {
    private(set) var diagnostics: [LintDiagnostic] = []

    override func visit(_ node: FunctionParameterSyntax) -> SyntaxVisitorContinueKind {
        reportDefaultArgument(node.defaultValue)
        return .visitChildren
    }

    override func visit(_ node: EnumCaseParameterSyntax) -> SyntaxVisitorContinueKind {
        reportDefaultArgument(node.defaultValue)
        return .visitChildren
    }

    private func reportDefaultArgument(_ value: InitializerClauseSyntax?) {
        guard let value else { return }

        diagnostics.append(
            LintDiagnostic(
                position: value.equal.positionAfterSkippingLeadingTrivia,
                message: "Pass this argument explicitly. [no_default_arguments]"
            )
        )
    }
}
