import SwiftLintSupport
import SwiftSyntax

extension DependencyVisitor {
    func checkPagination(_ node: FunctionCallExprSyntax, called: String) {
        let member = node.calledExpression.as(MemberAccessExprSyntax.self)?.declName.baseName.text
        if member == "onScrollVisibilityChange" || member == "onScrollTargetVisibilityChange"
            || called == "TCGScrollPaginationTrigger"
        {
            reject(node, "Use TCGCollectionList and its continuation footer.")
        }
    }
}
