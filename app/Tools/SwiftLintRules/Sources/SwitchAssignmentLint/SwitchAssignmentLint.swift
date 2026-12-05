import SwiftLintSupport
import SwiftSyntax

@main
enum SwitchAssignmentLint {
    static func main() {
        SwiftLintCommand.run(name: "SwitchAssignmentLint", scope: .allFiles, inspect: inspect)
    }

    static func inspect(_ tree: SourceFileSyntax) -> [LintDiagnostic] {
        let visitor = SwitchAssignmentVisitor(viewMode: .sourceAccurate)
        visitor.walk(tree)
        return visitor.diagnostics
    }
}

private final class SwitchAssignmentVisitor: SyntaxVisitor {
    private(set) var diagnostics: [LintDiagnostic] = []

    override func visit(_ node: SwitchExprSyntax) -> SyntaxVisitorContinueKind {
        guard node.parent?.is(ExpressionStmtSyntax.self) == true else { return .visitChildren }
        guard let first = node.cases.first.flatMap(assignmentTarget) else { return .visitChildren }
        guard node.cases.dropFirst().allSatisfy({ assignmentTarget($0) == first }) else { return .visitChildren }

        diagnostics.append(
            LintDiagnostic(
                position: node.switchKeyword.positionAfterSkippingLeadingTrivia,
                message: "Assign the result of the switch expression once. [prefer_switch_expression]"
            )
        )
        return .visitChildren
    }

    private func assignmentTarget(_ element: SwitchCaseListSyntax.Element) -> String? {
        guard let branch = element.as(SwitchCaseSyntax.self), branch.statements.count == 1,
            let expression = branch.statements.first?.item.as(SequenceExprSyntax.self)
        else { return nil }
        let operands = expression.elements
        guard operands.count >= 3 else { return nil }
        let assignment = operands.index(after: operands.startIndex)
        guard operands[assignment].is(AssignmentExprSyntax.self),
            !operands.dropFirst(2).contains(where: { $0.is(AssignmentExprSyntax.self) }),
            let target = operands.first
        else { return nil }

        if let reference = target.as(DeclReferenceExprSyntax.self) {
            let name = reference.baseName.text
            let bindings = PatternBindingVisitor(name: name)
            bindings.walk(branch.label)
            return bindings.bindsName ? nil : name
        }
        guard let member = target.as(MemberAccessExprSyntax.self),
            member.base?.as(DeclReferenceExprSyntax.self)?.baseName.tokenKind == .keyword(.self)
        else { return nil }
        return "self.\(member.declName.baseName.text)"
    }
}

private final class PatternBindingVisitor: SyntaxVisitor {
    private let name: String
    private(set) var bindsName = false

    init(name: String) {
        self.name = name
        super.init(viewMode: .sourceAccurate)
    }

    override func visit(_ node: IdentifierPatternSyntax) -> SyntaxVisitorContinueKind {
        if node.identifier.text == name { bindsName = true }
        return .skipChildren
    }
}
