// swift-tools-version: 6.4
import PackageDescription

let package = Package(
    name: "TCGContracts",
    platforms: [.macOS(.v15), .iOS(.v18)],
    products: [.library(name: "TCGContracts", targets: ["TCGContracts"])],
    dependencies: [.package(path: "../TCGDomain")],
    targets: [
        .target(
            name: "TCGContracts",
            dependencies: ["TCGDomain"],
            swiftSettings: [.enableUpcomingFeature("ApproachableConcurrency"), .treatAllWarnings(as: .error)]
        )
    ]
)
