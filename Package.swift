// swift-tools-version:6.1
import PackageDescription

let package = Package(
    name: "Vinyl33",
    platforms: [.macOS(.v15)],
    targets: [
        .executableTarget(
            name: "Vinyl33",
            path: "Sources/Vinyl33"
        )
    ]
)
