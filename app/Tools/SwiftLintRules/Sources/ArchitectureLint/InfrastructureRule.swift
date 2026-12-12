import SwiftLintSupport
import SwiftSyntax

extension DependencyVisitor {
    func checkInfrastructure(_ node: FunctionCallExprSyntax, called: String) {
        if ["TCGClient.default", "TCGClient", "Client", "SQLiteSnapshotContainer", "Keychain"].contains(called)
            || called.hasPrefix("URLSession.shared.")
        {
            reject(node, "Inject an operation instead of constructing infrastructure in a view.")
        }
    }
}
