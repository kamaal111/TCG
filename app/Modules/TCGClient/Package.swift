// swift-tools-version: 6.4
// The swift-tools-version declares the minimum version of Swift required to build this package.

import PackageDescription

let package = Package(
    name: "TCGClient",
    defaultLocalization: "en",
    platforms: [.macOS(.v15), .iOS(.v18)],
    products: [
        .library(name: "TCGClient", targets: ["TCGClient"])
    ],
    dependencies: [
        .package(path: "../TCGContracts"),
        .package(path: "../TCGDomain"),
        .package(url: "https://github.com/apple/swift-openapi-generator", .upToNextMajor(from: "1.14.4")),
        .package(url: "https://github.com/apple/swift-http-types", .upToNextMajor(from: "1.8.0")),
        .package(url: "https://github.com/apple/swift-openapi-runtime", .upToNextMajor(from: "1.13.4")),
        .package(url: "https://github.com/apple/swift-openapi-urlsession", .upToNextMajor(from: "1.4.0")),
        .package(url: "https://github.com/Kamaalio/KamaalSwift", .upToNextMajor(from: "4.1.0")),
        .package(url: "https://github.com/Kamaalio/kamaal-auth", .upToNextMinor(from: "0.4.0")),
        .package(path: "../TCGUtils"),
    ],
    targets: [
        .target(
            name: "TCGClient",
            dependencies: [
                "TCGContracts",
                "TCGDomain",
                .product(name: "HTTPTypes", package: "swift-http-types"),
                .product(name: "OpenAPIURLSession", package: "swift-openapi-urlsession"),
                .product(name: "OpenAPIRuntime", package: "swift-openapi-runtime"),
                .product(name: "KamaalLogger", package: "KamaalSwift"),
                .product(name: "KamaalExtensions", package: "KamaalSwift"),
                .product(name: "KamaalAuth", package: "kamaal-auth"),
                "TCGUtils",
            ],
            swiftSettings: [
                .enableUpcomingFeature("ApproachableConcurrency"),
                .treatAllWarnings(as: .error),
            ],
            plugins: [
                .plugin(name: "OpenAPIGenerator", package: "swift-openapi-generator"),
                .plugin(name: "CardSearchRulesPlugin"),
            ],
        ),
        .executableTarget(
            name: "EmbedCardSearchRules",
            resources: [.embedInCode("card-search-rules.json"), .embedInCode("card-languages.json")]
        ),
        .plugin(name: "CardSearchRulesPlugin", capability: .buildTool(), dependencies: ["EmbedCardSearchRules"]),
        .testTarget(
            name: "TCGClientTests",
            dependencies: [
                "TCGDomain",
                "TCGClient",
                .product(name: "HTTPTypes", package: "swift-http-types"),
                .product(name: "OpenAPIRuntime", package: "swift-openapi-runtime"),
                .product(name: "KamaalAuth", package: "kamaal-auth"),
                .product(name: "KamaalAuthTestSupport", package: "kamaal-auth"),
            ],
            resources: [.copy("Fixtures/CardSearchCases.json")],
            swiftSettings: [
                .enableUpcomingFeature("ApproachableConcurrency"),
                .treatAllWarnings(as: .error),
            ],
        ),
    ]
)
