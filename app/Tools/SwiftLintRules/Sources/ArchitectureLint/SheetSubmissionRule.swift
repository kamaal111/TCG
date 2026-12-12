import SwiftLintSupport
import SwiftSyntax

extension DependencyVisitor {
    func checkSheetSubmission(_ node: FunctionCallExprSyntax, called: String) {
        guard ["Button", "SwiftUI.Button"].contains(called) else { return }
        let tokens = node.tokens(viewMode: .sourceAccurate)
        let actions = ["submit", "save", "createCollection"]
        if tokens.contains(where: { actions.contains($0.text) })
            && tokens.contains(where: { $0.text == "ProgressView" })
        {
            reject(node, "Use TCGSheetSubmitButton for an asynchronous editor action.")
        }
    }
}
