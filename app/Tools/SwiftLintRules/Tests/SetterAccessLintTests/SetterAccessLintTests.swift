import SwiftLintSupport
import Testing

@testable import SetterAccessLint

struct SetterAccessLintTests {
    @Test(arguments: ["internal", "package", "fileprivate", "public", "open"])
    func rejectsNonPrivateSetterAccess(access: String) {
        let source = "public \(access)(set) var count = 0"

        #expect(
            SwiftLintCommand.diagnostics(in: source, file: "Example.swift", inspect: SetterAccessLint.inspect) == [
                "Example.swift:1:8: error: Use private(set) for explicit setter access. [private_setter_access]"
            ]
        )
    }

    @Test func acceptsPrivateSettersAndOrdinaryAccessModifiers() {
        let source = """
            struct Counter {
                public private(set) var count = 0
                package var label = ""
                internal var enabled = true
                fileprivate var capacity = 1
                func load(limit: Int = 10) {}
            }
            """

        #expect(
            SwiftLintCommand.diagnostics(in: source, file: "Example.swift", inspect: SetterAccessLint.inspect).isEmpty
        )
    }
}
