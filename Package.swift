// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "ExitMonitor",
    platforms: [.macOS(.v13)],
    products: [.executable(name: "ExitMonitor", targets: ["ExitMonitor"])],
    targets: [
        .executableTarget(name: "ExitMonitor", path: "Sources", exclude: ["Info.plist"]),
        .testTarget(name: "ExitMonitorTests", dependencies: ["ExitMonitor"], path: "Tests"),
    ]
)
