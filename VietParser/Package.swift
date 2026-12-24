// swift-tools-version:5.9
import PackageDescription

let package = Package(
    name: "VietParser",
    platforms: [.iOS(.v17), .macOS(.v13)],
    products: [.library(name: "VietParser", targets: ["VietParser"])],
    targets: [
        .target(name: "VietParser"),
        .testTarget(name: "VietParserTests", dependencies: ["VietParser"]),
    ]
)
