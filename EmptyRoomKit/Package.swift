// swift-tools-version: 6.2
import PackageDescription

let package = Package(
    name: "EmptyRoomKit",
    platforms: [.macOS("27.0")],
    products: [
        .library(name: "EmptyRoomKit", targets: ["EmptyRoomKit"]),
    ],
    targets: [
        .target(name: "EmptyRoomKit"),
        .testTarget(name: "EmptyRoomKitTests", dependencies: ["EmptyRoomKit"]),
    ]
)
