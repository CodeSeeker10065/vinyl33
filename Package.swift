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
        // Unit tests and offscreen renders (never shipped: build-app.sh
        // only copies the Vinyl33 product).
        .testTarget(
            name: "Vinyl33Tests",
            dependencies: ["Vinyl33"],
            path: "Tests/Vinyl33Tests",
            resources: [.copy("Fixtures")]
        ),
    ]
)
