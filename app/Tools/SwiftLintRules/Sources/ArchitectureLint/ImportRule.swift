import SwiftLintSupport
import SwiftSyntax

extension DependencyVisitor {
    func checkImport(_ node: ImportDeclSyntax) {
        guard let module = node.path.first?.name.text else { return }
        if ["TCGDomain", "TCGListCore", "TCGContracts"].contains(target) {
            if module != "Foundation" && !(target == "TCGContracts" && module == "TCGDomain") {
                reject(node, "Move \(module) to an adapter or presentation target.")
            }
        } else if target == "TCGDesignSystem" && ["TCGModels", "TCGClient", "TCGFeatureUI"].contains(module) {
            reject(node, "Move model-specific controls to TCGFeatureUI.")
        } else if target.hasSuffix("Core")
            && ["SwiftUI", "UIKit", "AppKit", "TCGDesignSystem", "TCGFeatureUI"].contains(module)
        {
            reject(node, "Keep rendering in the feature screen.")
        } else if target != "TCGApp" && Self.screens.contains(module) {
            reject(node, "Inject the \(module) destination from TCGApp.")
        }
    }
}
