// swift-tools-version: 6.1
import PackageDescription

let package = Package(
    name: "MP3Parity",
    platforms: [.macOS("10.15.4")],
    dependencies: [.package(name: "CodecUnderTest", path: "../..")],
    targets: [
        .executableTarget(name: "Reference", dependencies: [
            .product(name: "OxideAVMP3", package: "CodecUnderTest"),
        ]),
    ]
)
