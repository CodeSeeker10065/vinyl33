// swift-tools-version:6.1
import PackageDescription

let package = Package(
    name: "Vinyl33",
    platforms: [.macOS(.v15)],
    targets: [
        .executableTarget(
            name: "Vinyl33",
            path: "Sources/Vinyl33"
        ),
        .testTarget(
            name: "Vinyl33Tests",
            dependencies: ["Vinyl33"],
            path: "Tests/Vinyl33Tests"
        ),
    ]
)
