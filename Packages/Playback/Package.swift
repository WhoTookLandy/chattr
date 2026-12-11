// swift-tools-version: 6.2

import PackageDescription

// Playback: stream video & audio playback stack extracted from Features (#111).
// Owns:
//   - PlaybackCenter / PlaybackSlot / PlaybackAudioSession / StreamNowPlaying
//   - StreamEngine seam (NativeStreamEngine + WebStreamEngine)
//   - NativePlayer (AVPlayer + PiP) & TwitchWebPlayer (WKWebView)
//   - TwitchHLS / TwitchLLHLSProxy / LLHLSVariantTrack / CMAFChunkParser
//   - PlaybackPreferences / PlayerSettings / StreamPlaybackPolicy / PlaybackPhase
//
// Dependency direction:
//   Core, Accounts (+TwitchKit) → Playback → Features → chattr app target

let package = Package(
    name: "Playback",
    platforms: [.iOS(.v26), .macOS(.v26)],
    products: [
        .library(name: "Playback", targets: ["Playback"]),
    ],
    dependencies: [
        .package(path: "../Core"),
        .package(path: "../Accounts"),
        .package(url: "https://github.com/AndrewBeshay/TwitchKit.git", exact: "0.3.4"),
    ],
    targets: [
        .target(
            name: "Playback",
            dependencies: [
                "Core",
                "Accounts",
                .product(name: "TwitchKit", package: "TwitchKit"),
            ],
            path: "Sources/Playback",
            swiftSettings: [.swiftLanguageMode(.v6)]
        ),
        .testTarget(
            name: "PlaybackTests",
            dependencies: [
                "Playback",
                "Core",
                "Accounts",
                .product(name: "TwitchKit", package: "TwitchKit"),
            ],
            path: "Tests/PlaybackTests",
            swiftSettings: [.swiftLanguageMode(.v6)]
        ),
    ]
)
