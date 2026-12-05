// swift-tools-version:5.9
import PackageDescription

let package = Package(
    name: "Nivra",
    platforms: [.macOS(.v13)],
    targets: [
        .executableTarget(
            name: "Nivra",
            path: "Sources/Nivra"
        )
    ]
)
