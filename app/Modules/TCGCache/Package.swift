// swift-tools-version: 6.4

import PackageDescription

let package = Package(
    name: "TCGCache",
    platforms: [.macOS(.v15), .iOS(.v18)],
    products: [.library(name: "TCGCache", targets: ["TCGCache"])],
    targets: [
        .target(
            name: "TCGCache",
            swiftSettings: [
                .enableUpcomingFeature("ApproachableConcurrency"),
                .treatAllWarnings(as: .error),
            ]
        ),
        .testTarget(
            name: "TCGCacheTests",
            dependencies: ["TCGCache"],
            swiftSettings: [
                .enableUpcomingFeature("ApproachableConcurrency"),
                .treatAllWarnings(as: .error),
            ]
        ),
    ]
)
