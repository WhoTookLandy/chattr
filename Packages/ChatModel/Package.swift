// swift-tools-version: 6.2

import PackageDescription

// ChatModel: the platform-neutral presentation-layer types between incoming
// chat events and the SwiftUI rows that render chat. Owns:
//
//   - ChatLine / LineRun: display-ready message lines and inline runs
//   - PlatformSeam: neutral incoming message/notice/badge/emote shapes
//   - Normalizer: pure sync function IncomingChatMessage + EmoteIndex → ChatLine
//   - IRCTagParser: shared IRCv3 tag/emote/ACTION parser
//
// Dependency direction (this package depends on these — nothing in this
// list depends back, preventing cycles):
//
//   ChatModel
//     └─ EmoteSources      (Emote type + EmoteIndex snapshot access)
//
// ChatModel intentionally does NOT depend on TwitchKit, Channels, or Features:
// platform adapters live in Channels so adding another chat platform never
// ripples into ChatModel.

let package = Package(
    name: "ChatModel",
    platforms: [.iOS(.v26), .macOS(.v15)],
    products: [
        .library(name: "ChatModel", targets: ["ChatModel"]),
    ],
    dependencies: [
        .package(path: "../EmoteSources"),
    ],
    targets: [
        .target(
            name: "ChatModel",
            dependencies: [
                "EmoteSources",
            ],
            path: "Sources/ChatModel",
            swiftSettings: [.swiftLanguageMode(.v6)]
        ),
        .testTarget(
            name: "ChatModelTests",
            dependencies: ["ChatModel"],
            path: "Tests/ChatModelTests"
        ),
    ]
)
