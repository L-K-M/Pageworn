// swift-tools-version: 5.10
import PackageDescription

// Also run the portable contracts and audio probes on a Mac without an iOS runtime.
let package = Package(
    name: "Pageworn", platforms: [.macOS("15.0")],
    dependencies: [
        .package(url: "https://github.com/sbooth/ogg-binary-xcframework", exact: "0.1.3"),
        .package(url: "https://github.com/sbooth/vorbis-binary-xcframework", exact: "0.1.2"),
        .package(url: "https://github.com/sbooth/opus-binary-xcframework", exact: "0.3.0"),
    ],
    targets: [
        .target(
            name: "Pageworn",
            dependencies: [
                .product(name: "ogg", package: "ogg-binary-xcframework"),
                .product(name: "vorbis", package: "vorbis-binary-xcframework"),
                .product(name: "opus", package: "opus-binary-xcframework"),
            ], path: "Pageworn",
            exclude: [
                "PagewornApp.swift", "Library.swift", "Downloads.swift", "Playback.swift", "Materials.swift",
                "Details.swift", "PlayerView.swift", "Settings.swift", "Widgets.swift", "CarLibrary.swift",
            ],
            sources: [
                "SleepPlan.swift", "Timeline.swift", "Books.swift", "Connection.swift", "FileSink.swift", "Media.swift",
                "ScrubClaim.swift",
            ],
            swiftSettings: [.enableUpcomingFeature("BareSlashRegexLiterals")]),
        .testTarget(name: "PagewornTests", dependencies: ["Pageworn"], path: "Tests"),
    ]
)
