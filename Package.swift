// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "PortiKiller",
    platforms: [.macOS(.v14)],
    products: [
        .executable(name: "PortiKiller", targets: ["PortiKiller"])
    ],
    targets: [
        .target(name: "PortiKit"),
        .executableTarget(name: "PortiKiller", dependencies: ["PortiKit"]),
        .testTarget(name: "PortiKitTests", dependencies: ["PortiKit"])
    ]
)
