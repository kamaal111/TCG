import SwiftLintSupport
import Testing

@testable import SwitchAssignmentLint

struct SwitchAssignmentLintTests {
    @Test(arguments: [
        "switch input { case .first: value = 1; default: value = 2 }",
        "switch input { case .first: self.value = 1; default: self.value = 2 }",
        "switch input { case .first: self = .first; @unknown default: self = .second }",
        "switch input { case .some(let amount): value = amount + 1; case nil: value = 0 }",
    ])
    func reportsSwitchesThatOnlyAssignToOneTarget(source: String) {
        #expect(
            Self.diagnostics(source) == [
                "Example.swift:1:1: error: Assign the result of the switch expression once. [prefer_switch_expression]"
            ]
        )
    }

    @Test(arguments: [
        "let value = switch input { case .first: 1; default: 2 }",
        "switch input { case .first: value = 1; default: other = 2 }",
        "switch input { case .first: value = 1; default: value = 2; log() }",
        "switch input { case .first: value = 1; default: return }",
        "switch input { case .first: value += 1; default: value += 2 }",
        "switch input { case .first: values[index()] = 1; default: values[index()] = 2 }",
        "switch input { case .number(var value): value = 1; default: value = 2 }",
        "switch input { case .first: use(value); default: use(other) }",
        "switch input {\n#if os(macOS)\ncase .first: value = 1\n#endif\ndefault: value = 2\n}",
    ])
    func acceptsSwitchesWithoutASingleAssignmentTarget(source: String) {
        #expect(Self.diagnostics(source).isEmpty)
    }

    private static func diagnostics(_ source: String) -> [String] {
        SwiftLintCommand.diagnostics(in: source, file: "Example.swift", inspect: SwitchAssignmentLint.inspect)
    }
}
