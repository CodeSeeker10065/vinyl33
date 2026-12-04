// swift-tools-version:6.1
import PackageDescription

let package = Package(
    name: "Platter",
    platforms: [.macOS(.v15)],
    targets: [
        .executableTarget(
            name: "Platter",
            path: "Sources/Platter"
        )
    ]
)
