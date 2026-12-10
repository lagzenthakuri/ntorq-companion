// swift-tools-version:5.9
// Pure-Swift protocol layer: no CoreBluetooth, no UIKit, so `swift test` runs on Linux too.
import PackageDescription

let package = Package(
    name: "NtorqProtocol",
    platforms: [.iOS(.v17), .macOS(.v13)],
    products: [
        .library(name: "NtorqProtocol", targets: ["NtorqProtocol"]),
    ],
    targets: [
        .target(name: "NtorqProtocol"),
        .testTarget(name: "NtorqProtocolTests", dependencies: ["NtorqProtocol"]),
    ]
)
