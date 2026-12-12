// swift-tools-version: 6.4
// The swift-tools-version declares the minimum version of Swift required to build this package.

import PackageDescription

let package = Package(
    name: "TCGApp",
    defaultLocalization: "en",
    platforms: [.macOS(.v15), .iOS(.v18)],
    products: [
        .library(name: "TCGApp", targets: ["TCGApp"])
    ],
    dependencies: [
        .package(url: "https://github.com/Kamaalio/KamaalSwift", .upToNextMajor(from: "4.1.0")),
        .package(url: "https://github.com/Kamaalio/kamaal-auth", .upToNextMinor(from: "0.4.0")),
        .package(path: "../TCGFeatures"),
        .package(path: "../TCGClient"),
        .package(path: "../TCGDesignSystem"),
        .package(path: "../TCGImageLoading"),
        .package(path: "../TCGCache"),
        .package(path: "../TCGUtils"),
    ],
    targets: [
        .target(
            name: "TCGOfflineStorage",
            dependencies: ["TCGCache", "TCGClient"],
            swiftSettings: [.enableUpcomingFeature("ApproachableConcurrency"), .treatAllWarnings(as: .error)]
        ),
        .target(
            name: "TCGApp",
            dependencies: [
                "TCGOfflineStorage",
                .product(name: "KamaalExtensions", package: "KamaalSwift"),
                .product(name: "KamaalUI", package: "KamaalSwift"),
                .product(name: "TCGCards", package: "TCGFeatures"),
                .product(name: "TCGPreferences", package: "TCGFeatures"),
                .product(name: "TCGListSupport", package: "TCGFeatures"),
                .product(name: "TCGSearch", package: "TCGFeatures"),
                .product(name: "TCGSets", package: "TCGFeatures"),
                .product(name: "TCGSettings", package: "TCGFeatures"),
                .product(name: "TCGWishlist", package: "TCGFeatures"),
                .product(name: "TCGSearchCore", package: "TCGFeatures"),
                .product(name: "TCGCardDetails", package: "TCGFeatures"),
                .product(name: "TCGWishlistCore", package: "TCGFeatures"),
                .product(name: "KamaalAuth", package: "kamaal-auth"),
                .product(name: "KamaalLogger", package: "KamaalSwift"),
                .product(name: "TCGCache", package: "TCGCache"),
                "TCGUtils",
                "TCGClient",
                "TCGDesignSystem",
                "TCGImageLoading",
            ],
            swiftSettings: [
                .enableUpcomingFeature("ApproachableConcurrency"),
                .treatAllWarnings(as: .error),
            ],
        ),
        .testTarget(
            name: "TCGAppTests",
            dependencies: [
                "TCGOfflineStorage",
                "TCGApp",
                "TCGClient",
                .product(name: "TCGCache", package: "TCGCache"),
                .product(name: "KamaalAuth", package: "kamaal-auth"),
                .product(name: "KamaalLogger", package: "KamaalSwift"),
                .product(name: "TCGCards", package: "TCGFeatures"),
                .product(name: "TCGPreferences", package: "TCGFeatures"),
                .product(name: "TCGSnapshotTesting", package: "TCGFeatures"),
                .product(name: "TCGTestUtils", package: "TCGUtils"),
            ],
            exclude: ["__Snapshots__"]
        ),
    ]
)
