// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "HDEject",
    platforms: [
        .macOS(.v14)
    ],
    products: [
        .executable(name: "HDEject", targets: ["HDEject"])
    ],
    targets: [
        .executableTarget(
            name: "HDEject",
            path: "Sources/HDEject"
        )
    ]
)
