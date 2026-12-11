import Testing
import Foundation
import ChatModel
import EmoteSources
import TwitchKit
@testable import Channels

@Suite("TwitchNormalizerAdapter (TwitchKit → ChatModel seam)")
struct TwitchNormalizerAdapterTests {

    private let testStamp = Date(timeIntervalSince1970: 1_700_000_000)

    private func makeEmote(_ name: String) -> Emote {
        Emote(
            id: "test:\(name)",
            name: name,
            urls: [.x2: URL(string: "https://example.com/\(name).webp")!],
            isAnimated: false,
            isZeroWidth: false,
            source: .sevenTV
        )
    }

    @Test("Adapts EventSubRaid into a platform-neutral raid bubble")
    func adaptsRaid() throws {
        let json = """
        {
            "from_broadcaster_user_id": "77",
            "from_broadcaster_user_login": "raider",
            "from_broadcaster_user_name": "Raider",
            "to_broadcaster_user_id": "1",
            "to_broadcaster_user_login": "broadcaster",
            "to_broadcaster_user_name": "Broadcaster",
            "viewers": 42
        }
        """
        let decoder = JSONDecoder()
        decoder.keyDecodingStrategy = .convertFromSnakeCase
        let raid = try decoder.decode(EventSubRaid.self, from: Data(json.utf8))
        let id = Normalizer.raidLineID(fromBroadcasterUserId: raid.fromBroadcasterUserId, receivedAt: testStamp)
        let line = Normalizer.line(from: raid, id: id, timestamp: testStamp)
        #expect(line.id == "raid-77-1700000000000")
        #expect(line.kind == .raidBubble(.init(fromBroadcasterDisplayName: "Raider", viewers: 42)))
    }

    @Test("Adapts EventSubChatNotification announcement with badges, mention, and Twitch + 3P emotes")
    func adaptsAnnouncement() throws {
        let json = """
        {
            "broadcaster_user_id": "1",
            "broadcaster_user_login": "hello_kiko",
            "broadcaster_user_name": "hello_kiko",
            "chatter_user_id": "1001",
            "chatter_user_login": "streamelements",
            "chatter_user_name": "StreamElements",
            "color": "#5B99FF",
            "badges": [
                { "set_id": "moderator", "id": "1", "info": "" }
            ],
            "system_message": "",
            "message_id": "ann-1",
            "message": {
                "text": "Check out @Landy keekoLove KEKW",
                "fragments": [
                    { "type": "text", "text": "Check out " },
                    {
                        "type": "mention",
                        "text": "@Landy",
                        "mention": {
                            "user_id": "42",
                            "user_login": "landy",
                            "user_name": "Landy"
                        }
                    },
                    { "type": "text", "text": " " },
                    {
                        "type": "emote",
                        "text": "keekoLove",
                        "emote": {
                            "id": "emotesv2_abc123",
                            "emote_set_id": "999",
                            "owner_id": "1",
                            "format": ["static"]
                        }
                    },
                    { "type": "text", "text": " KEKW" }
                ]
            },
            "notice_type": "announcement",
            "announcement": { "color": "PURPLE" }
        }
        """
        let decoder = JSONDecoder()
        decoder.keyDecodingStrategy = .convertFromSnakeCase
        let notification = try decoder.decode(EventSubChatNotification.self, from: Data(json.utf8))

        let kekw = makeEmote("KEKW")
        let line = try #require(Normalizer.line(
            from: notification,
            emoteSnapshot: ["KEKW": kekw],
            currentUserLogin: "landy",
            timestamp: testStamp
        ))

        #expect(line.id == "ann-1")
        #expect(line.kind == .announcementBubble(.init(color: .purple)))
        #expect(line.originalBadges == [ChatBadgeReference(setId: "moderator", id: "1")])
        #expect(line.isHighlighted == true)
        #expect(line.runs[2] == .mention(login: "landy", isMe: true))
        #expect(line.runs[3] == .twitchEmote(
            reference: PlatformEmoteReference(id: "emotesv2_abc123", emoteSetId: "999", format: ["static"]),
            displayName: "keekoLove"
        ))
        #expect(line.runs[4] == .emote(kekw))
    }

    @Test("Maps TwitchKit.ConnectionState to neutral ChatConnectionState")
    func adaptsConnectionState() {
        #expect(ChatConnectionState(ConnectionState.connecting) == .connecting)
        #expect(ChatConnectionState(ConnectionState.connected) == .connected)
        #expect(ChatConnectionState(ConnectionState.reconnecting) == .reconnecting)
        #expect(ChatConnectionState(ConnectionState.disconnected) == .disconnected)
    }
}
