import Foundation
import SwiftLintSupport
import Testing

@testable import OneViewPerFileLint

struct OneViewPerFileLintTests {
    @Test(arguments: [
        ("/workspace/app/TCG/ContentView.swift", true),
        ("/workspace/app/Modules/TCGFeatures/Sources/Feature/ContentView.swift", true),
        ("/workspace/app/Modules/TCGFeatures/Tests/FeatureTests/Fixtures.swift", false),
        ("/workspace/app/Tools/SwiftLintRules/Sources/Lint.swift", false),
    ])
    func `Limits the view rule to app sources`(path: String, expected: Bool) {
        #expect(SwiftLintCommand.Scope.productionAppSources.includes(URL(filePath: path)) == expected)
    }

    @Test func `Rejects multiple nonprivate views`() {
        let source = """
            struct First: View {}
            package struct Second: SwiftUI.View {}
            """
        let diagnostics = SwiftLintCommand.diagnostics(
            in: source,
            file: "Example.swift",
            inspect: OneViewPerFileLint.inspect
        )
        #expect(diagnostics.count == 1)
        #expect(diagnostics.first?.contains("[one_view_per_file]") == true)
    }

    @Test func `Permits private and nested views`() {
        let source = """
            struct First: View {
                struct Nested: View {}
            }
            struct Presentation {}
            actor Store {
                struct Nested: View {}
            }
            private struct Helper: View {}
            extension First {
                struct Nested: View {}
            }
            """
        #expect(
            SwiftLintCommand.diagnostics(in: source, file: "Example.swift", inspect: OneViewPerFileLint.inspect).isEmpty
        )
    }
}
