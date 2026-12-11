import Foundation
import ChatModel
import EmoteSources
import TwitchKit

// MARK: - TwitchKit → ChatModel platform seam adapters

extension ChatBadgeReference {
    public init(_ badge: TwitchKit.ChatBadge) {
        self.init(setId: badge.setId, id: badge.id, info: badge.info)
    }
}

extension PlatformEmoteReference {
    public init(_ emote: TwitchKit.EmoteReference) {
        self.init(
            id: emote.id,
            emoteSetId: emote.emoteSetId,
            format: emote.format ?? ["static"]
        )
    }
}

extension ChatConnectionState {
    public init(_ state: TwitchKit.ConnectionState) {
        switch state {
        case .connecting: self = .connecting
        case .connected: self = .connected
        case .reconnecting: self = .reconnecting
        case .waitingForNetwork: self = .waitingForNetwork
        case .disconnected: self = .disconnected
        }
    }
}

extension IncomingChatFragment {
    public static func from(_ fragments: [TwitchKit.ChatFragment]) -> [IncomingChatFragment] {
        fragments.map { fragment in
            switch fragment.type {
            case .text:
                return .text(fragment.text)
            case .emote:
                if let ref = fragment.emote {
                    return .emote(reference: PlatformEmoteReference(ref), text: fragment.text)
                }
                return .text(fragment.text)
            case .mention:
                if let mention = fragment.mention {
                    return .mention(userLogin: mention.userLogin)
                }
                return .text(fragment.text)
            case .cheermote:
                if let cheer = fragment.cheermote {
                    return .cheermote(prefix: cheer.prefix, bits: cheer.bits, tier: cheer.tier)
                }
                return .text(fragment.text)
            case .unknown:
                return .text(fragment.text)
            }
        }
    }
}

extension IncomingChatMessage {
    public init(_ message: TwitchKit.ChatMessage) {
        self.init(
            messageId: message.messageId,
            chatterUserId: message.chatterUserId,
            chatterUserLogin: message.chatterUserLogin,
            chatterUserName: message.chatterUserName,
            color: message.color,
            badges: message.badges.map(ChatBadgeReference.init),
            fragments: IncomingChatFragment.from(message.message.fragments),
            reply: message.reply.map { reply in
                IncomingChatReply(
                    parentMessageId: reply.parentMessageId,
                    parentUserLogin: reply.parentUserLogin,
                    parentUserName: reply.parentUserName,
                    parentMessageBody: reply.parentMessageBody,
                    threadMessageId: reply.threadMessageId
                )
            }
        )
    }
}

extension IncomingChatRaid {
    public init(_ raid: TwitchKit.EventSubRaid) {
        self.init(
            fromBroadcasterUserId: raid.fromBroadcasterUserId,
            fromBroadcasterUserName: raid.fromBroadcasterUserName,
            viewers: raid.viewers
        )
    }
}

extension IncomingChatNotice {
    public init?(_ notification: TwitchKit.EventSubChatNotification) {
        let payload: Payload
        switch notification.noticeType {
        case "sub":
            guard let sub = notification.sub else { return nil }
            payload = .sub(
                tier: Self.tier(from: sub.subTier, isPrime: sub.isPrime),
                monthsCount: sub.durationMonths,
                isResub: false,
                isGift: false,
                isPrime: sub.isPrime
            )
        case "resub":
            guard let resub = notification.resub else { return nil }
            payload = .sub(
                tier: Self.tier(from: resub.subTier, isPrime: resub.isPrime),
                monthsCount: resub.cumulativeMonths,
                isResub: true,
                isGift: resub.isGift,
                isPrime: resub.isPrime
            )
        case "sub_gift":
            guard let gift = notification.subGift else { return nil }
            payload = .sub(
                tier: Self.tier(from: gift.subTier, isPrime: false),
                monthsCount: gift.durationMonths,
                isResub: false,
                isGift: true,
                isPrime: false
            )
        case "community_sub_gift":
            guard let community = notification.communitySubGift else { return nil }
            payload = .sub(
                tier: Self.tier(from: community.subTier, isPrime: false),
                monthsCount: nil,
                isResub: false,
                isGift: true,
                isPrime: false
            )
        case "raid":
            guard let raid = notification.raid else { return nil }
            payload = .raid(fromDisplayName: raid.userName, viewers: raid.viewerCount)
        case "announcement":
            payload = .announcement(colorName: notification.announcement?.color)
        case "charity_donation", "bits_badge_tier",
             "prime_paid_upgrade", "gift_paid_upgrade", "pay_it_forward":
            payload = .system
        default:
            return nil
        }

        self.init(
            messageId: notification.messageId,
            chatterUserId: notification.chatterUserId,
            chatterUserLogin: notification.chatterUserLogin,
            chatterUserName: notification.chatterUserName,
            color: notification.color ?? "",
            badges: notification.badges.map(ChatBadgeReference.init),
            systemMessage: notification.systemMessage,
            messageText: notification.message.text,
            fragments: IncomingChatFragment.from(notification.message.fragments),
            payload: payload
        )
    }

    private static func tier(from twitchTier: SubscriptionTier, isPrime: Bool) -> ChatLine.SubBubble.Tier {
        if isPrime { return .prime }
        switch twitchTier {
        case .tier1: return .t1
        case .tier2: return .t2
        case .tier3: return .t3
        case .prime: return .prime
        case .unknown: return .t1
        }
    }
}

// MARK: - Convenience Normalizer bridges for TwitchKit callers in Channels

extension Normalizer {
    public static func normalize(
        message: TwitchKit.ChatMessage,
        emoteSnapshot: [String: Emote],
        currentUserLogin: String,
        timestamp: Date,
        highlightKeywords: [String] = [],
        badges: [ChatLine.AuthorBadge] = []
    ) -> ChatLine {
        normalize(
            message: IncomingChatMessage(message),
            emoteSnapshot: emoteSnapshot,
            currentUserLogin: currentUserLogin,
            timestamp: timestamp,
            highlightKeywords: highlightKeywords,
            badges: badges
        )
    }

    public static func line(
        from notification: TwitchKit.EventSubChatNotification,
        emoteSnapshot: [String: Emote] = [:],
        currentUserLogin: String = "",
        timestamp: Date
    ) -> ChatLine? {
        guard let notice = IncomingChatNotice(notification) else { return nil }
        return line(
            from: notice,
            emoteSnapshot: emoteSnapshot,
            currentUserLogin: currentUserLogin,
            timestamp: timestamp
        )
    }

    public static func line(
        from raid: TwitchKit.EventSubRaid,
        id: String,
        timestamp: Date
    ) -> ChatLine {
        line(from: IncomingChatRaid(raid), id: id, timestamp: timestamp)
    }
}
