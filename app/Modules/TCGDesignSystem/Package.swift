// swift-tools-version: 6.4
// The swift-tools-version declares the minimum version of Swift required to build this package.

import PackageDescription

let package = Package(
    name: "TCGDesignSystem",
    defaultLocalization: "en",
    platforms: [.macOS(.v15), .iOS(.v18)],
    products: [
        .library(name: "TCGDesignSystem", targets: ["TCGDesignSystem"]),
        .library(name: "TCGScrollTesting", targets: ["TCGScrollTesting"]),
    ],
    dependencies: [
        .package(url: "https://github.com/Kamaalio/KamaalSwift", .upToNextMajor(from: "4.1.0")),
        .package(url: "https://github.com/pointfreeco/swift-snapshot-testing", .upToNextMajor(from: "1.19.7")),
        .package(path: "../TCGModels"),
        .package(path: "../TCGClient"),
        .package(path: "../TCGImageLoading"),
        .package(path: "../TCGUtils"),
    ],
    targets: [
        .target(
            name: "TCGDesignSystem",
            dependencies: [
                .product(name: "KamaalExtensions", package: "KamaalSwift"),
                .product(name: "KamaalPopUp", package: "KamaalSwift"),
                .product(name: "KamaalUI", package: "KamaalSwift"),
                "TCGModels",
                "TCGClient",
                "TCGImageLoading",
            ],
            resources: [.process("Localizable.xcstrings")],
            swiftSettings: [
                .enableUpcomingFeature("ApproachableConcurrency"),
                .treatAllWarnings(as: .error),
            ],
        ),
        .target(
            name: "TCGScrollTesting",
            swiftSettings: [
                .enableUpcomingFeature("ApproachableConcurrency"),
                .treatAllWarnings(as: .error),
            ]
        ),
        .testTarget(
            name: "TCGDesignSystemTests",
            dependencies: [
                "TCGDesignSystem",
                "TCGScrollTesting",
                .product(name: "TCGTestUtils", package: "TCGUtils"),
                .product(name: "SnapshotTesting", package: "swift-snapshot-testing"),
            ],
            exclude: ["__Snapshots__"],
            swiftSettings: [
                .enableUpcomingFeature("ApproachableConcurrency"),
                .treatAllWarnings(as: .error),
            ],
        ),
    ]
)
