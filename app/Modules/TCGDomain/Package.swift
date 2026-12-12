// swift-tools-version: 6.4
import PackageDescription

let package = Package(
    name: "TCGDomain",
    platforms: [.macOS(.v15), .iOS(.v18)],
    products: [.library(name: "TCGDomain", targets: ["TCGDomain"])],
    targets: [
        .target(
            name: "TCGDomain",
            swiftSettings: [.enableUpcomingFeature("ApproachableConcurrency"), .treatAllWarnings(as: .error)]
        )
    ]
)
