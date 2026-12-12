import SwiftLintSupport

@testable import ArchitectureLint

func architectureDiagnostics(target: String, source: String) -> [String] {
    let file = "/app/Modules/Features/Sources/\(target)/ExampleScreen.swift"
    return SwiftLintCommand.diagnostics(in: source, file: file) { tree in
        ArchitectureLint.inspect(tree, file: file)
    }
}
