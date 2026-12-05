// swift-tools-version: 6.4
// The swift-tools-version declares the minimum version of Swift required to build this package.

import PackageDescription

let package = Package(
    name: "TCGUtils",
    platforms: [.macOS(.v15), .iOS(.v18)],
    products: [
        .library(name: "TCGUtils", targets: ["TCGUtils"]),
        .library(name: "TCGTestUtils", targets: ["TCGTestUtils"]),
    ],
    dependencies: [
        .package(url: "https://github.com/Kamaalio/KamaalSwift", .upToNextMajor(from: "4.1.0"))
    ],
    targets: [
        .target(
            name: "TCGUtils",
            dependencies: [.product(name: "KamaalLogger", package: "KamaalSwift")],
            swiftSettings: [
                .enableUpcomingFeature("ApproachableConcurrency"),
                .treatAllWarnings(as: .error),
            ],
        ),
        .target(
            name: "TCGTestUtils",
            swiftSettings: [
                .enableUpcomingFeature("ApproachableConcurrency"),
                .treatAllWarnings(as: .error),
            ]
        ),
        .testTarget(
            name: "TCGUtilsTests",
            dependencies: ["TCGUtils", .product(name: "KamaalLogger", package: "KamaalSwift")],
            swiftSettings: [
                .enableUpcomingFeature("ApproachableConcurrency"),
                .treatAllWarnings(as: .error),
            ],
        ),
    ]
)
