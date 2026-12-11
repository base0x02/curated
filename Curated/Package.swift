// swift-tools-version:6.2
import PackageDescription

let package = Package(
    name: "Curated",
    platforms: [.macOS(.v26)],
    targets: [
        .executableTarget(
            name: "Curated",
            path: "Sources/Curated",
            // SwiftPM stamps the binary's SDK as its deployment target, so AppKit and AVKit would follow the macOS 26
            // look rather than the SDK's. Stamp the real SDK instead.
            linkerSettings: [.unsafeFlags(["-Xlinker", "-platform_version", "-Xlinker", "macos",
                                           "-Xlinker", "26.0", "-Xlinker", "27.0"])]
        )
    ],
    swiftLanguageModes: [.v5]
)
