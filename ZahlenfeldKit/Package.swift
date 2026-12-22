// swift-tools-version: 6.2
import PackageDescription

let package = Package(
    name: "ZahlenfeldKit",
    platforms: [.iOS(.v26), .macOS(.v26), .macCatalyst(.v26)],
    products: [.library(name: "ZahlenfeldKit", targets: ["ZahlenfeldKit"])],
    targets: [
        .target(name: "ZahlenfeldKit"),
        .testTarget(name: "ZahlenfeldKitTests", dependencies: ["ZahlenfeldKit"], resources: [.copy("Fixtures")]),
    ]
)
