// swift-tools-version: 6.1
import PackageDescription

let package = Package(
    name: "OxideAVMP3",
    platforms: [.macOS("10.15.4")],
    products: [.library(name: "OxideAVMP3", targets: ["OxideAVMP3"])],
    targets: [
        .target(name: "OxideAVMP3"),
        .testTarget(name: "OxideAVMP3Tests", dependencies: ["OxideAVMP3"], resources: [.copy("Fixtures")]),
    ]
)
