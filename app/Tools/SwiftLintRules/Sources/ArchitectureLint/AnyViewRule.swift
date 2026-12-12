import SwiftLintSupport
import SwiftSyntax

extension ArchitectureLint {
    static func erasedViews(in tree: SourceFileSyntax) -> [LintDiagnostic] {
        let tokens = tree.tokens(viewMode: .sourceAccurate)
        return tokens.compactMap { token -> LintDiagnostic? in
            guard case .identifier(let name) = token.tokenKind, name == "AnyView" || name == "`AnyView`" else {
                return nil
            }
            return LintDiagnostic(
                position: token.positionAfterSkippingLeadingTrivia,
                message: "Use a generic View, some View or @ViewBuilder instead of AnyView. [architecture]"
            )
        }
    }
}
