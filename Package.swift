// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "AudioLane",
    platforms: [
        .macOS(.v14)
    ],
    products: [
        .executable(name: "AudioLane", targets: ["AudioLane"])
    ],
    targets: [
        .executableTarget(
            name: "AudioLane",
            path: "Sources/AudioLane",
            linkerSettings: [
                .linkedFramework("AppKit"),
                .linkedFramework("SwiftUI"),
                .linkedFramework("CoreAudio"),
                .linkedFramework("AudioToolbox"),
                .linkedFramework("ServiceManagement")
            ]
        )
    ]
)
