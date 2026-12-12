import Testing
import Foundation
import ChatModel
import TwitchKit
@testable import Features

@Suite("Chat backlog features (#13, #14, #15, custom bots)")
@MainActor
struct ChatBacklogFeaturesTests {

    private func makeLine(id: String, authorId: String = "u1", kind: ChatLine.Kind = .message) -> ChatLine {
        ChatLine(
            id: id,
            kind: kind,
            authorUserId: authorId,
            authorDisplayName: "User",
            authorUserLogin: "user",
            runs: [.text("hello")],
            timestamp: Date(timeIntervalSince1970: 1_700_000_000)
        )
    }

    // MARK: - #14 Deleted message hiding in ChatBuffer

    @Test("ChatBuffer with hidesDeleted=true removes mutated-to-deleted lines and emits .removed")
    func bufferHidesDeletedLines() {
        var buffer = ChatBuffer(cap: 10)
        buffer.setHidesDeleted(true)
        _ = buffer.takeChanges()

        buffer.append(makeLine(id: "m1"))
        buffer.append(makeLine(id: "m2"))
        _ = buffer.takeChanges()
        #expect(buffer.lines.map(\.id) == ["m1", "m2"])

        buffer.mutate(id: "m1") { $0.markingDeleted() }
        let changes = buffer.takeChanges()
        #expect(buffer.lines.map(\.id) == ["m2"])
        #expect(changes == [.removed(id: "m1")])
    }

    @Test("ChatBuffer with hidesDeleted=true clears matching user lines on timeout")
    func bufferHidesDeletedOnTimeout() {
        var buffer = ChatBuffer(cap: 10)
        buffer.setHidesDeleted(true)
        buffer.append(makeLine(id: "m1", authorId: "bad"))
        buffer.append(makeLine(id: "m2", authorId: "good"))
        buffer.append(makeLine(id: "m3", authorId: "bad"))
        _ = buffer.takeChanges()

        buffer.mutateMatching(authorUserId: "bad") { $0.markingDeleted() }
        #expect(buffer.lines.map(\.id) == ["m2"])
    }

    // MARK: - #15 Per-type notice filters

    @Test("Per-type notice filters selectively hide subs, raids, and announcements")
    func noticeFilters() {
        let subLine = makeLine(id: "s1", kind: .subBubble(.init(
            chatterDisplayName: "Sub",
            tier: .t1,
            monthsCount: 1,
            isResub: false,
            isGift: false,
            isPrime: false,
            systemMessage: "Sub subscribed",
            userMessage: nil
        )))
        let raidLine = makeLine(id: "r1", kind: .raidBubble(.init(
            fromBroadcasterDisplayName: "Raider",
            viewers: 50
        )))
        let annLine = makeLine(id: "a1", kind: .announcementBubble(.init(color: .blue)))
        let msgLine = makeLine(id: "m1", kind: .message)

        let hideSubs = ChatViewerPolicy(
            viewerUserId: "me",
            filters: .init(showSubNotices: false, showRaidNotices: true, showAnnouncementNotices: true),
            highlightKeywords: []
        )
        #expect(hideSubs.hides(row: subLine))
        #expect(!hideSubs.hides(row: raidLine))
        #expect(!hideSubs.hides(row: annLine))
        #expect(!hideSubs.hides(row: msgLine))

        let hideRaidsAndAnn = ChatViewerPolicy(
            viewerUserId: "me",
            filters: .init(showSubNotices: true, showRaidNotices: false, showAnnouncementNotices: false),
            highlightKeywords: []
        )
        #expect(!hideRaidsAndAnn.hides(row: subLine))
        #expect(hideRaidsAndAnn.hides(row: raidLine))
        #expect(hideRaidsAndAnn.hides(row: annLine))
    }

    // MARK: - Custom bot list

    @Test("Custom bot logins normalize, deduplicate, and match when hideBots is enabled")
    func customBotList() {
        let suiteName = "chattr.test.customBots.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suiteName)!
        defer { defaults.removePersistentDomain(forName: suiteName) }

        #expect(ChatFilterSettings.addCustomBotLogin(" @ChannelBot ", defaults: defaults))
        #expect(!ChatFilterSettings.addCustomBotLogin("channelbot", defaults: defaults))
        #expect(ChatFilterSettings.customBotLogins(defaults: defaults) == ["channelbot"])

        let custom = Set(ChatFilterSettings.customBotLogins(defaults: defaults))
        #expect(ChatFilterSettings.shouldHide(
            authorLogin: "ChannelBot",
            text: "welcome!",
            hideCommands: false,
            hideBots: true,
            customBotLogins: custom
        ))
        #expect(!ChatFilterSettings.shouldHide(
            authorLogin: "ChannelBot",
            text: "welcome!",
            hideCommands: false,
            hideBots: false,
            customBotLogins: custom
        ))

        ChatFilterSettings.removeCustomBotLogin("channelbot", defaults: defaults)
        #expect(ChatFilterSettings.customBotLogins(defaults: defaults).isEmpty)
    }

    // MARK: - #13 PinnedMessageBannerModel

    @Test("PinnedMessageBannerModel tracks dismissal per message id and respects endsAt expiry")
    func pinnedBannerLifecycle() throws {
        func decodePinned(id: String, endsAtISO: String?) throws -> PinnedChatMessage {
            let endsAtJSON = endsAtISO.map { "\"\($0)\"" } ?? "null"
            let json = """
            {
              "message_id": "\(id)",
              "broadcaster_id": "1",
              "sender_user_id": "2",
              "sender_user_login": "mod",
              "sender_user_name": "Mod",
              "pinned_by_user_id": "2",
              "pinned_by_user_login": "mod",
              "pinned_by_user_name": "Mod",
              "message": { "text": "Rules in panel!", "fragments": [] },
              "starts_at": "2026-12-01T00:00:00Z",
              "ends_at": \(endsAtJSON),
              "updated_at": "2026-12-01T00:00:00Z"
            }
            """
            let decoder = JSONDecoder()
            decoder.keyDecodingStrategy = .convertFromSnakeCase
            decoder.dateDecodingStrategy = .iso8601
            return try decoder.decode(PinnedChatMessage.self, from: Data(json.utf8))
        }

        let model = PinnedMessageBannerModel()
        let now = ISO8601DateFormatter().date(from: "2026-12-01T00:05:00Z")!

        let pin1 = try decodePinned(id: "pin-1", endsAtISO: "2026-12-01T00:10:00Z")
        model.apply(pin1)
        #expect(model.visibleMessage(now: now)?.messageId == "pin-1")

        // Dismissing hides pin-1 even if re-applied.
        model.dismiss()
        #expect(model.visibleMessage(now: now) == nil)
        model.apply(pin1)
        #expect(model.visibleMessage(now: now) == nil)

        // A new pin clears the dismissal.
        let pin2 = try decodePinned(id: "pin-2", endsAtISO: "2026-12-01T00:10:00Z")
        model.apply(pin2)
        #expect(model.visibleMessage(now: now)?.messageId == "pin-2")

        // Past endsAt hides automatically.
        let afterExpiry = ISO8601DateFormatter().date(from: "2026-12-01T00:11:00Z")!
        #expect(model.visibleMessage(now: afterExpiry) == nil)
        model.expireIfNeeded(now: now)
        #expect(model.pinnedMessage?.messageId == "pin-2")
        model.expireIfNeeded(now: try #require(pin2.endsAt))
        #expect(model.pinnedMessage == nil)

        let permanent = try decodePinned(id: "pin-3", endsAtISO: nil)
        model.apply(permanent)
        model.expireIfNeeded(now: .distantFuture)
        #expect(model.pinnedMessage?.messageId == "pin-3")
    }
}
