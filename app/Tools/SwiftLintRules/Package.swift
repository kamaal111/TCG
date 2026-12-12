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
        .executableTarget(name: "CollectionLayoutLint", dependencies: ["SwiftLintSupport", swiftSyntax]),
        .testTarget(name: "CollectionLayoutLintTests", dependencies: ["CollectionLayoutLint", "SwiftLintSupport"]),
        .executableTarget(name: "TestNameLint", dependencies: ["SwiftLintSupport", swiftSyntax]),
        .testTarget(name: "TestNameLintTests", dependencies: ["TestNameLint", "SwiftLintSupport"]),
        .executableTarget(name: "ArchitectureLint", dependencies: ["SwiftLintSupport", swiftSyntax]),
        .testTarget(name: "ArchitectureLintTests", dependencies: ["ArchitectureLint", "SwiftLintSupport"]),
        .executableTarget(name: "DefaultArgumentLint", dependencies: ["SwiftLintSupport", swiftSyntax]),
        .executableTarget(name: "OneViewPerFileLint", dependencies: ["SwiftLintSupport", swiftSyntax]),
        .testTarget(name: "DefaultArgumentLintTests", dependencies: ["DefaultArgumentLint", "SwiftLintSupport"]),
        .testTarget(name: "OneViewPerFileLintTests", dependencies: ["OneViewPerFileLint", "SwiftLintSupport"]),
    ]
)
