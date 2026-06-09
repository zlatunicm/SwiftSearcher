// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "SwiftSearcher",
    platforms: [
        .iOS(.v13),
        .macOS(.v10_15),
        .tvOS(.v13),
        .watchOS(.v6)
    ],
    products: [
        .library(name: "SwiftSearcher", targets: ["SwiftSearcher"])
    ],
    targets: [
        .target(name: "SwiftSearcher"),
        .testTarget(name: "SwiftSearcherTests", dependencies: ["SwiftSearcher"])
    ]
)
