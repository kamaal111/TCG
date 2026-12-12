import SwiftLintSupport
import SwiftSyntax

@main
enum CollectionLayoutLint {
    static func main() {
        SwiftLintCommand.run(name: "CollectionLayoutLint", scope: .allFiles, inspect: inspect)
    }

    static func inspect(_ tree: SourceFileSyntax) -> [LintDiagnostic] {
        let visitor = CollectionLayoutVisitor(tree: tree)
        visitor.walk(tree)
        return visitor.diagnostics
    }
}

private final class CollectionLayoutVisitor: SyntaxVisitor {
    private let locations: SourceLocationConverter
    private(set) var diagnostics: [LintDiagnostic] = []

    init(tree: SourceFileSyntax) {
        locations = SourceLocationConverter(fileName: "", tree: tree)
        super.init(viewMode: .sourceAccurate)
    }

    override func visit(_ node: ArrayExprSyntax) -> SyntaxVisitorContinueKind {
        check(node, elements: node.elements)
        return .visitChildren
    }

    override func visit(_ node: DictionaryExprSyntax) -> SyntaxVisitorContinueKind {
        if case .elements(let elements) = node.content {
            check(node, elements: elements)
        }
        return .visitChildren
    }

    private func check<Elements: Collection>(_ literal: some SyntaxProtocol, elements: Elements)
    where Elements.Element: SyntaxProtocol {
        guard line(literal.positionAfterSkippingLeadingTrivia) != line(literal.endPositionBeforeTrailingTrivia) else {
            return
        }
        for (previous, current) in zip(elements, elements.dropFirst()) {
            let start = current.positionAfterSkippingLeadingTrivia
            if line(previous.endPositionBeforeTrailingTrivia) == line(start) {
                diagnostics.append(
                    LintDiagnostic(
                        position: start,
                        message: "Put each element of a multiline collection on its own line. [collection_layout]"
                    )
                )
            }
        }
    }

    private func line(_ position: AbsolutePosition) -> Int {
        locations.location(for: position).line
    }
}
