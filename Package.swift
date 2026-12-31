// swift-tools-version: 6.2
import PackageDescription

let package = Package(
    name: "OrbitRing",
    platforms: [.macOS(.v15)],
    products: [.executable(name: "OrbitRing", targets: ["OrbitRing"])],
    targets: [
        .target(name: "OrbitCore"),
        .executableTarget(name: "OrbitRing", dependencies: ["OrbitCore"]),
        .testTarget(name: "OrbitCoreTests", dependencies: ["OrbitCore"])
    ],
    swiftLanguageModes: [.v6]
)
