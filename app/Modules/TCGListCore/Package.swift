// swift-tools-version: 6.4
import PackageDescription

let package = Package(
    name: "TCGListCore",
    platforms: [.macOS(.v15), .iOS(.v18)],
    products: [.library(name: "TCGListCore", targets: ["TCGListCore"])],
    targets: [
        .target(
            name: "TCGListCore",
            swiftSettings: [.enableUpcomingFeature("ApproachableConcurrency"), .treatAllWarnings(as: .error)]
        )
    ]
)
