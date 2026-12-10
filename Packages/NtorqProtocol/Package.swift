// swift-tools-version:5.9
// Pure-Swift layers: no CoreBluetooth, no UIKit, so `swift test` runs on Linux too.
//   NtorqProtocol: dashboard frames.   RideCore: rides, mileage, reports, maintenance.
import PackageDescription

let package = Package(
    name: "NtorqProtocol",
    platforms: [.iOS(.v17), .macOS(.v13)],
    products: [
        .library(name: "NtorqProtocol", targets: ["NtorqProtocol"]),
        .library(name: "RideCore", targets: ["RideCore"]),
    ],
    targets: [
        .target(name: "NtorqProtocol"),
        .target(name: "RideCore", dependencies: ["NtorqProtocol"]),
        .testTarget(name: "NtorqProtocolTests", dependencies: ["NtorqProtocol"]),
        .testTarget(name: "RideCoreTests", dependencies: ["RideCore", "NtorqProtocol"]),
    ]
)
