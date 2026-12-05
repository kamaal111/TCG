import SwiftLintSupport
import SwiftSyntax

@main
enum OneViewPerFileLint {
    static func main() {
        SwiftLintCommand.run(name: "OneViewPerFileLint", scope: .productionAppSources, inspect: inspect)
    }

    static func inspect(_ tree: SourceFileSyntax) -> [LintDiagnostic] {
        let visitor = TopLevelViewVisitor(viewMode: .sourceAccurate)
        visitor.walk(tree)
        return visitor.diagnostics
    }
}

private final class TopLevelViewVisitor: SyntaxVisitor {
    private var foundView = false
    private(set) var diagnostics: [LintDiagnostic] = []

    override func visit(_ node: StructDeclSyntax) -> SyntaxVisitorContinueKind {
        check(name: node.name, modifiers: node.modifiers, inheritance: node.inheritanceClause)
        return .skipChildren
    }

    override func visit(_ node: ClassDeclSyntax) -> SyntaxVisitorContinueKind {
        check(name: node.name, modifiers: node.modifiers, inheritance: node.inheritanceClause)
        return .skipChildren
    }

    override func visit(_ node: EnumDeclSyntax) -> SyntaxVisitorContinueKind {
        check(name: node.name, modifiers: node.modifiers, inheritance: node.inheritanceClause)
        return .skipChildren
    }

    override func visit(_ node: ActorDeclSyntax) -> SyntaxVisitorContinueKind { .skipChildren }

    override func visit(_ node: ProtocolDeclSyntax) -> SyntaxVisitorContinueKind { .skipChildren }

    override func visit(_ node: ExtensionDeclSyntax) -> SyntaxVisitorContinueKind { .skipChildren }

    override func visit(_ node: FunctionDeclSyntax) -> SyntaxVisitorContinueKind { .skipChildren }

    override func visit(_ node: VariableDeclSyntax) -> SyntaxVisitorContinueKind { .skipChildren }

    private func check(name: TokenSyntax, modifiers: DeclModifierListSyntax, inheritance: InheritanceClauseSyntax?) {
        guard !modifiers.contains(where: { [.keyword(.private), .keyword(.fileprivate)].contains($0.name.tokenKind) }),
            inheritance?.inheritedTypes.contains(where: {
                ["View", "SwiftUI.View"].contains($0.type.trimmedDescription)
            })
                == true
        else { return }

        if foundView {
            diagnostics.append(
                LintDiagnostic(
                    position: name.positionAfterSkippingLeadingTrivia,
                    message: "Move this non-private top-level View into its own file. [one_view_per_file]"
                )
            )
        }
        foundView = true
    }
}
