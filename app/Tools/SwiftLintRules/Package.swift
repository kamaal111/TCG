// swift-tools-version: 6.4

import PackageDescription

let swiftSyntax: Target.Dependency = .product(name: "SwiftSyntax", package: "swift-syntax")

let package = Package(
    name: "SwiftLintRules",
    platforms: [.macOS(.v15)],
    dependencies: [.package(url: "https://github.com/swiftlang/swift-syntax", exact: "604.0.0")],
    targets: [
        .target(
            name: "SwiftLintSupport",
            dependencies: [swiftSyntax, .product(name: "SwiftParser", package: "swift-syntax")]
        ),
        .executableTarget(name: "DefaultArgumentLint", dependencies: ["SwiftLintSupport", swiftSyntax]),
        .executableTarget(name: "SetterAccessLint", dependencies: ["SwiftLintSupport", swiftSyntax]),
        .executableTarget(name: "SwitchAssignmentLint", dependencies: ["SwiftLintSupport", swiftSyntax]),
        .executableTarget(name: "OneViewPerFileLint", dependencies: ["SwiftLintSupport", swiftSyntax]),
        .testTarget(name: "DefaultArgumentLintTests", dependencies: ["DefaultArgumentLint", "SwiftLintSupport"]),
        .testTarget(name: "SetterAccessLintTests", dependencies: ["SetterAccessLint", "SwiftLintSupport"]),
        .testTarget(name: "SwitchAssignmentLintTests", dependencies: ["SwitchAssignmentLint", "SwiftLintSupport"]),
        .testTarget(name: "OneViewPerFileLintTests", dependencies: ["OneViewPerFileLint", "SwiftLintSupport"]),
    ]
)
