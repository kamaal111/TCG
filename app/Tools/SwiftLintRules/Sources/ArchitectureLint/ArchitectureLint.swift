import Foundation
import SwiftLintSupport
import SwiftSyntax

@main
enum ArchitectureLint {
    static func main() {
        SwiftLintCommand.runWithPath(name: "ArchitectureLint", scope: .allFiles, inspect: inspect)
    }

    static func inspect(_ tree: SourceFileSyntax, file: String) -> [LintDiagnostic] {
        let path = URL(filePath: file).pathComponents
        let erasedViews = erasedViews(in: tree)
        guard let index = path.lastIndex(of: "Sources"), index + 1 < path.count else { return erasedViews }
        let visitor = DependencyVisitor(target: path[index + 1], file: file)
        visitor.walk(tree)
        return erasedViews + visitor.diagnostics
    }
}

final class DependencyVisitor: SyntaxVisitor {
    let target: String
    let file: String
    private(set) var diagnostics: [LintDiagnostic] = []
    static let screens: Set<String> = ["TCGSettings", "TCGSearch", "TCGWishlist", "TCGCards", "TCGSets"]

    init(target: String, file: String) {
        self.target = target
        self.file = file
        super.init(viewMode: .sourceAccurate)
    }

    func reject(_ node: some SyntaxProtocol, _ message: String) {
        diagnostics.append(
            .init(position: node.positionAfterSkippingLeadingTrivia, message: "\(target): \(message) [architecture]")
        )
    }

    override func visit(_ node: ImportDeclSyntax) -> SyntaxVisitorContinueKind {
        checkImport(node)
        return .skipChildren
    }

    override func visit(_ node: FunctionCallExprSyntax) -> SyntaxVisitorContinueKind {
        guard Self.screens.contains(target) || target == "TCGCardDetails" else { return .skipChildren }
        let called = node.calledExpression.trimmedDescription
        checkPagination(node, called: called)
        if file.hasSuffix("Screen.swift") || file.contains("/Views/") {
            checkInfrastructure(node, called: called)
            checkSheetSubmission(node, called: called)
        }
        return .visitChildren
    }
}
