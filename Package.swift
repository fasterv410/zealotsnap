// swift-tools-version: 6.2
import PackageDescription

let package = Package(
    name: "ZealotSnap",
    platforms: [.macOS(.v15)],
    targets: [
        .target(name: "SnapCore"),
        .executableTarget(
            name: "ZealotSnap",
            dependencies: ["SnapCore"],
            swiftSettings: [.defaultIsolation(MainActor.self)]
        ),
        .testTarget(name: "SnapCoreTests", dependencies: ["SnapCore"]),
        .testTarget(
            name: "ZealotSnapTests",
            dependencies: ["ZealotSnap", "SnapCore"],
            swiftSettings: [.defaultIsolation(MainActor.self)]
        ),
    ]
)
