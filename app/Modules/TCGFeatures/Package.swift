// swift-tools-version: 6.4
// The swift-tools-version declares the minimum version of Swift required to build this package.

import PackageDescription

let package = Package(
    name: "TCGFeatures",
    defaultLocalization: "en",
    platforms: [.macOS(.v15), .iOS(.v18)],
    products: [
        .library(name: "TCGSnapshotTesting", targets: ["TCGSnapshotTesting"]),
        .library(name: "TCGPreferences", targets: ["TCGPreferences"]),
        .library(name: "TCGCards", targets: ["TCGCards"]),
        .library(name: "TCGListSupport", targets: ["TCGListSupport"]),
        .library(name: "TCGSearch", targets: ["TCGSearch"]),
        .library(name: "TCGSets", targets: ["TCGSets"]),
        .library(name: "TCGSettings", targets: ["TCGSettings"]),
        .library(name: "TCGWishlist", targets: ["TCGWishlist"]),
    ],
    dependencies: [
        .package(url: "https://github.com/gonzalezreal/textual", .upToNextMinor(from: "0.5.0")),
        .package(url: "https://github.com/Kamaalio/KamaalSwift", .upToNextMajor(from: "4.1.0")),
        .package(url: "https://github.com/apple/swift-http-types", .upToNextMajor(from: "1.8.0")),
        .package(url: "https://github.com/apple/swift-openapi-runtime", .upToNextMajor(from: "1.13.4")),
        .package(url: "https://github.com/pointfreeco/swift-snapshot-testing", .upToNextMajor(from: "1.19.7")),
        .package(url: "https://github.com/Kamaalio/kamaal-auth", .upToNextMinor(from: "0.3.0")),
        .package(path: "../TCGClient"),
        .package(path: "../TCGDesignSystem"),
        .package(path: "../TCGModels"),
        .package(path: "../TCGUtils"),
        .package(path: "../TCGCache"),
    ],
    targets: [
        .target(
            name: "TCGListSupport",
            dependencies: [
                "TCGClient", .product(name: "KamaalExtensions", package: "KamaalSwift"),
                .product(name: "TCGCache", package: "TCGCache"),
            ]
        ),
        .target(
            name: "TCGPreferences",
            dependencies: [
                "TCGUtils",
                "TCGClient", .product(name: "KamaalAuth", package: "kamaal-auth"),
                .product(name: "KamaalLogger", package: "KamaalSwift"), .product(name: "TCGCache", package: "TCGCache"),
            ],
            resources: [.process("Localizable.xcstrings")],
            swiftSettings: [.enableUpcomingFeature("ApproachableConcurrency"), .treatAllWarnings(as: .error)]
        ),
        .target(
            name: "TCGCardDetails",
            dependencies: [
                .product(name: "KamaalUI", package: "KamaalSwift"), "TCGClient", "TCGDesignSystem", "TCGPreferences",
                "TCGWishlist",
            ],
            resources: [.process("Localizable.xcstrings")],
            swiftSettings: [
                .enableUpcomingFeature("ApproachableConcurrency"),
                .treatAllWarnings(as: .error),
            ]
        ),
        .target(
            name: "TCGCards",
            dependencies: [
                "TCGWishlist",
                "TCGSearchHelp",
                "TCGListSupport",
                .product(name: "TCGCache", package: "TCGCache"),
                "TCGPreferences",
                .product(name: "KamaalUI", package: "KamaalSwift"),
                .product(name: "KamaalUtils", package: "KamaalSwift"),
                .product(name: "KamaalLogger", package: "KamaalSwift"),
                .product(name: "KamaalExtensions", package: "KamaalSwift"),
                "TCGDesignSystem",
                "TCGClient",
                "TCGModels",
                "TCGCardDetails",
                "TCGUtils",
            ],
            swiftSettings: [
                .enableUpcomingFeature("ApproachableConcurrency"),
                .treatAllWarnings(as: .error),
            ],
        ),
        .target(
            name: "TCGSearchHelp",
            dependencies: [
                "TCGClient",
                .product(name: "Textual", package: "textual"),
            ],
            resources: [
                .embedInCode("Resources/all-games.md"),
                .embedInCode("Resources/card-name.md"),
                .embedInCode("Resources/checklist.md"),
                .embedInCode("Resources/checklist-illustrators.md"),
                .embedInCode("Resources/english-names.md"),
                .embedInCode("Resources/illustrator.md"),
                .embedInCode("Resources/languages.md"),
                .embedInCode("Resources/name-and-number.md"),
                .embedInCode("Resources/one-piece-number.md"),
                .embedInCode("Resources/one-piece-pricing.md"),
                .embedInCode("Resources/pokemon-number.md"),
                .embedInCode("Resources/pokemon-pricing.md"),
                .embedInCode("Resources/pricing-filters.md"),
                .embedInCode("Resources/printed-number.md"),
                .embedInCode("Resources/saved-fields.md"),
                .embedInCode("Resources/saved-filters.md"),
                .embedInCode("Resources/sets.md"),
            ],
            swiftSettings: [
                .enableUpcomingFeature("ApproachableConcurrency"),
                .treatAllWarnings(as: .error),
            ],
        ),
        .target(
            name: "TCGSearch",
            dependencies: [
                "TCGSearchHelp",
                "TCGUtils",
                .product(name: "KamaalExtensions", package: "KamaalSwift"),
                .product(name: "KamaalUI", package: "KamaalSwift"),
                "TCGListSupport",
                "TCGPreferences",
                .product(name: "KamaalLogger", package: "KamaalSwift"),
                .product(name: "TCGDesignSystem", package: "TCGDesignSystem"),
                "TCGCardDetails",
                "TCGClient",
                "TCGModels",
                "TCGWishlist",
            ],
            resources: [.process("Localizable.xcstrings")],
            swiftSettings: [
                .enableUpcomingFeature("ApproachableConcurrency"),
                .treatAllWarnings(as: .error),
            ],
        ),
        .target(
            name: "TCGSets",
            dependencies: [
                "TCGSearchHelp",
                "TCGUtils",
                "TCGCardDetails", "TCGClient", "TCGDesignSystem", "TCGListSupport", "TCGModels",
                .product(name: "TCGCache", package: "TCGCache"),
                .product(name: "KamaalLogger", package: "KamaalSwift"),
            ],
            resources: [.process("Localizable.xcstrings")],
            swiftSettings: [
                .enableUpcomingFeature("ApproachableConcurrency"),
                .treatAllWarnings(as: .error),
            ],
        ),
        .target(
            name: "TCGWishlist",
            dependencies: [
                "TCGUtils",
                "TCGClient", "TCGDesignSystem", "TCGListSupport",
                .product(name: "TCGCache", package: "TCGCache"),
                .product(name: "KamaalLogger", package: "KamaalSwift"),
            ],
            swiftSettings: [
                .enableUpcomingFeature("ApproachableConcurrency"),
                .treatAllWarnings(as: .error),
            ],
        ),
        .target(
            name: "TCGSettings",
            dependencies: [
                .product(name: "KamaalExtensions", package: "KamaalSwift"),
                .product(name: "KamaalUI", package: "KamaalSwift"),
                "TCGPreferences",
                .product(name: "KamaalAuth", package: "kamaal-auth"),
                .product(name: "KamaalLogger", package: "KamaalSwift"),
                "TCGCards",
                "TCGDesignSystem",
                "TCGUtils",
                .product(name: "TCGCache", package: "TCGCache"),
            ],
            swiftSettings: [
                .enableUpcomingFeature("ApproachableConcurrency"),
                .treatAllWarnings(as: .error),
            ],
        ),
        .target(
            name: "TCGSnapshotTesting",
            dependencies: [
                .product(name: "SnapshotTesting", package: "swift-snapshot-testing"),
                .product(name: "TCGScrollTesting", package: "TCGDesignSystem"),
                "TCGUtils",
            ],
            swiftSettings: [
                .enableUpcomingFeature("ApproachableConcurrency"),
                .treatAllWarnings(as: .error),
            ],
        ),
        .testTarget(
            name: "TCGPreferencesTests",
            dependencies: [
                "TCGPreferences", "TCGClient", .product(name: "HTTPTypes", package: "swift-http-types"),
                .product(name: "OpenAPIRuntime", package: "swift-openapi-runtime"),
                .product(name: "KamaalAuth", package: "kamaal-auth"),
                .product(name: "KamaalLogger", package: "KamaalSwift"),
            ],
            swiftSettings: [.enableUpcomingFeature("ApproachableConcurrency"), .treatAllWarnings(as: .error)]
        ),
        .testTarget(
            name: "TCGCardsTests",
            dependencies: [
                .product(name: "KamaalLogger", package: "KamaalSwift"),
                "TCGPreferences",
                .product(name: "KamaalAuth", package: "kamaal-auth"),
                .product(name: "HTTPTypes", package: "swift-http-types"),
                .product(name: "OpenAPIRuntime", package: "swift-openapi-runtime"),
                "TCGCards",
                "TCGClient",
                "TCGDesignSystem",
                "TCGSnapshotTesting",
                .product(name: "TCGTestUtils", package: "TCGUtils"),
                .product(name: "SnapshotTesting", package: "swift-snapshot-testing"),
            ],
            exclude: ["__Snapshots__"],
            swiftSettings: [
                .enableUpcomingFeature("ApproachableConcurrency"),
                .treatAllWarnings(as: .error),
            ],
        ),
        .testTarget(
            name: "TCGSearchTests",
            dependencies: [
                .product(name: "KamaalLogger", package: "KamaalSwift"),
                "TCGPreferences",
                .product(name: "KamaalAuth", package: "kamaal-auth"),
                "TCGSearch",
                "TCGSearchHelp",
                "TCGCardDetails",
                "TCGClient",
                "TCGDesignSystem",
                "TCGListSupport",
                "TCGSnapshotTesting",
                .product(name: "TCGTestUtils", package: "TCGUtils"),
                "TCGWishlist",
                .product(name: "HTTPTypes", package: "swift-http-types"),
                .product(name: "OpenAPIRuntime", package: "swift-openapi-runtime"),
                .product(name: "SnapshotTesting", package: "swift-snapshot-testing"),
            ],
            exclude: ["__Snapshots__"],
            swiftSettings: [
                .enableUpcomingFeature("ApproachableConcurrency"),
                .treatAllWarnings(as: .error),
            ],
        ),
        .testTarget(
            name: "TCGSetsTests",
            dependencies: [
                "TCGSets", "TCGClient", "TCGDesignSystem", "TCGListSupport", "TCGSnapshotTesting",
                .product(name: "TCGTestUtils", package: "TCGUtils"),
                .product(name: "KamaalLogger", package: "KamaalSwift"),
            ],
            exclude: ["__Snapshots__"],
            swiftSettings: [
                .enableUpcomingFeature("ApproachableConcurrency"),
                .treatAllWarnings(as: .error),
            ],
        ),
        .testTarget(
            name: "TCGSettingsTests",
            dependencies: [
                "TCGCards",
                "TCGPreferences",
                "TCGClient",
                .product(name: "KamaalAuth", package: "kamaal-auth"),
                .product(name: "KamaalLogger", package: "KamaalSwift"),
                "TCGSettings",
                "TCGSnapshotTesting",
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
