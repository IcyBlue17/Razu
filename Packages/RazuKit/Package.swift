// swift-tools-version: 6.0
import PackageDescription

// Razu is split into small, single-purpose modules.
//
//  RazuCore        Domain models, the MusicSource protocols and pure logic. No dependencies.
//  RazuLibrary     GRDB persistence, playlist sync and variant resolution.
//  RazuLyrics      LRC / TTML parsing into a common lyrics model.
//  RazuNetEase     Connector for a self-hosted NeteaseCloudMusicApi server.
//  RazuAppleMusic  Connector for Apple Music (MusicKit + amp-api for lyrics and motion artwork).
//  RazuLocal       Connector for files imported into the app sandbox.
//  RazuSecrets     Keychain-backed credential store. (Apple only)
//  RazuPlayback    AVQueuePlayer / ApplicationMusicPlayer engines, audio session, Now Playing. (iOS only)
//  RazuUI          UIKit design system and screens, following docs/design-spec.md. (iOS only)
//
// Everything except RazuSecrets, RazuPlayback and RazuUI builds and tests on Linux;
// those three compile to empty modules there.

let package = Package(
    name: "RazuKit",
    defaultLocalization: "zh-Hans",
    platforms: [.iOS(.v18), .macOS(.v15)],
    products: [
        .library(name: "RazuCore", targets: ["RazuCore"]),
        .library(name: "RazuLibrary", targets: ["RazuLibrary"]),
        .library(name: "RazuLyrics", targets: ["RazuLyrics"]),
        .library(name: "RazuNetEase", targets: ["RazuNetEase"]),
        .library(name: "RazuAppleMusic", targets: ["RazuAppleMusic"]),
        .library(name: "RazuLocal", targets: ["RazuLocal"]),
        .library(name: "RazuSecrets", targets: ["RazuSecrets"]),
        .library(name: "RazuPlayback", targets: ["RazuPlayback"]),
        .library(name: "RazuUI", targets: ["RazuUI"]),
    ],
    dependencies: [
        .package(url: "https://github.com/groue/GRDB.swift.git", from: "7.0.0"),
        .package(url: "https://github.com/kishikawakatsumi/KeychainAccess.git", from: "4.2.2"),
        .package(url: "https://github.com/kean/Nuke.git", from: "12.8.0"),
    ],
    targets: [
        .target(name: "RazuCore"),
        .target(
            name: "RazuLibrary",
            dependencies: [
                "RazuCore",
                .product(name: "GRDB", package: "GRDB.swift"),
            ]
        ),
        .target(name: "RazuLyrics", dependencies: ["RazuCore"]),
        .target(name: "RazuNetEase", dependencies: ["RazuCore", "RazuLyrics"]),
        .target(name: "RazuAppleMusic", dependencies: ["RazuCore", "RazuLyrics"]),
        .target(name: "RazuLocal", dependencies: ["RazuCore"]),
        .target(
            name: "RazuSecrets",
            dependencies: [
                "RazuCore",
                .product(name: "KeychainAccess", package: "KeychainAccess", condition: .when(platforms: [.iOS])),
            ]
        ),
        .target(
            name: "RazuPlayback",
            dependencies: ["RazuCore", "RazuLibrary"]
        ),
        .target(
            name: "RazuUI",
            dependencies: [
                "RazuCore",
                "RazuLibrary",
                "RazuLyrics",
                "RazuPlayback",
                "RazuNetEase",
                "RazuAppleMusic",
                "RazuLocal",
                .product(name: "Nuke", package: "Nuke", condition: .when(platforms: [.iOS])),
            ]
        ),

        .testTarget(name: "RazuCoreTests", dependencies: ["RazuCore"]),
        .testTarget(name: "RazuLibraryTests", dependencies: ["RazuLibrary"]),
        .testTarget(
            name: "RazuLyricsTests",
            dependencies: ["RazuLyrics"],
            resources: [.copy("Fixtures")]
        ),
        .testTarget(
            name: "RazuNetEaseTests",
            dependencies: ["RazuNetEase"],
            resources: [.copy("Fixtures")]
        ),
        .testTarget(name: "RazuAppleMusicTests", dependencies: ["RazuAppleMusic"]),
    ]
)
