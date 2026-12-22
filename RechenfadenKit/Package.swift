// swift-tools-version: 6.2
import PackageDescription

let package = Package(
    name: "RechenfadenKit",
    platforms: [.iOS(.v26), .macOS(.v26), .macCatalyst(.v26)],
    products: [.library(name: "RechenfadenKit", targets: ["RechenfadenKit"])],
    targets: [
        .target(name: "RechenfadenKit"),
        .testTarget(name: "RechenfadenKitTests", dependencies: ["RechenfadenKit"], resources: [.copy("Fixtures")]),
    ]
)
