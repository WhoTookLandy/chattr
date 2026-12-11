import Foundation

/// Platform-neutral reference to an unresolved chat badge carried on a
/// `ChatLine` (e.g. Twitch's `set_id` / `id` / `info`, or another platform's
/// equivalent). Replaces direct `TwitchKit.ChatBadge` coupling in `ChatModel`.
public struct ChatBadgeReference: Sendable, Equatable, Hashable, Codable {
    public let setId: String
    public let id: String
    public let info: String

    public init(setId: String, id: String, info: String = "") {
        self.setId = setId
        self.id = id
        self.info = info
    }
}

/// Platform-neutral reference to a native platform emote (e.g. Twitch's
/// `EmoteReference`). Replaces direct `TwitchKit.EmoteReference` coupling in
/// `ChatModel` and `Features` while preserving the exact CDN metadata fields.
public struct PlatformEmoteReference: Sendable, Equatable, Hashable, Codable {
    public let id: String
    public let emoteSetId: String
    public let format: [String]

    public init(id: String, emoteSetId: String = "", format: [String] = ["static"]) {
        self.id = id
        self.emoteSetId = emoteSetId
        self.format = format
    }
}

/// Platform-neutral chat connection state surfaced to UI layers without
/// coupling them to a specific transport SDK's enum.
public enum ChatConnectionState: Sendable, Equatable {
    case connecting
    case connected
    case reconnecting
    case waitingForNetwork
    case disconnected
}

/// One pre-tokenized fragment of an incoming platform chat message.
public enum IncomingChatFragment: Sendable, Equatable {
    case text(String)
    case emote(reference: PlatformEmoteReference, text: String)
    case mention(userLogin: String)
    case cheermote(prefix: String, bits: Int, tier: Int)
}

/// Platform-neutral reply metadata attached to an incoming chat message.
public struct IncomingChatReply: Sendable, Equatable {
    public let parentMessageId: String
    public let parentUserLogin: String
    public let parentUserName: String
    public let parentMessageBody: String
    public let threadMessageId: String

    public init(
        parentMessageId: String,
        parentUserLogin: String,
        parentUserName: String,
        parentMessageBody: String,
        threadMessageId: String
    ) {
        self.parentMessageId = parentMessageId
        self.parentUserLogin = parentUserLogin
        self.parentUserName = parentUserName
        self.parentMessageBody = parentMessageBody
        self.threadMessageId = threadMessageId
    }
}

/// Platform-neutral incoming chat message consumed by `Normalizer`.
/// Platform adapters (such as Twitch in `Channels`) map SDK payloads into
/// this shape so `ChatModel` stays free of platform SDK dependencies.
public struct IncomingChatMessage: Sendable, Equatable {
    public let messageId: String
    public let chatterUserId: String
    public let chatterUserLogin: String
    public let chatterUserName: String
    public let color: String
    public let badges: [ChatBadgeReference]
    public let fragments: [IncomingChatFragment]
    public let reply: IncomingChatReply?

    public init(
        messageId: String,
        chatterUserId: String,
        chatterUserLogin: String,
        chatterUserName: String,
        color: String = "",
        badges: [ChatBadgeReference] = [],
        fragments: [IncomingChatFragment],
        reply: IncomingChatReply? = nil
    ) {
        self.messageId = messageId
        self.chatterUserId = chatterUserId
        self.chatterUserLogin = chatterUserLogin
        self.chatterUserName = chatterUserName
        self.color = color
        self.badges = badges
        self.fragments = fragments
        self.reply = reply
    }
}

/// Platform-neutral incoming system/chat notice consumed by `Normalizer`.
public struct IncomingChatNotice: Sendable, Equatable {
    public enum Payload: Sendable, Equatable {
        case sub(tier: ChatLine.SubBubble.Tier, monthsCount: Int?, isResub: Bool, isGift: Bool, isPrime: Bool)
        case raid(fromDisplayName: String, viewers: Int)
        case announcement(colorName: String?)
        case system
    }

    public let messageId: String
    public let chatterUserId: String
    public let chatterUserLogin: String
    public let chatterUserName: String
    public let color: String
    public let badges: [ChatBadgeReference]
    public let systemMessage: String
    public let messageText: String
    public let fragments: [IncomingChatFragment]
    public let payload: Payload

    public init(
        messageId: String,
        chatterUserId: String = "",
        chatterUserLogin: String = "",
        chatterUserName: String = "",
        color: String = "",
        badges: [ChatBadgeReference] = [],
        systemMessage: String = "",
        messageText: String = "",
        fragments: [IncomingChatFragment] = [],
        payload: Payload
    ) {
        self.messageId = messageId
        self.chatterUserId = chatterUserId
        self.chatterUserLogin = chatterUserLogin
        self.chatterUserName = chatterUserName
        self.color = color
        self.badges = badges
        self.systemMessage = systemMessage
        self.messageText = messageText
        self.fragments = fragments
        self.payload = payload
    }
}

/// Platform-neutral incoming raid event consumed by `Normalizer`.
public struct IncomingChatRaid: Sendable, Equatable {
    public let fromBroadcasterUserId: String
    public let fromBroadcasterUserName: String
    public let viewers: Int

    public init(
        fromBroadcasterUserId: String,
        fromBroadcasterUserName: String,
        viewers: Int
    ) {
        self.fromBroadcasterUserId = fromBroadcasterUserId
        self.fromBroadcasterUserName = fromBroadcasterUserName
        self.viewers = viewers
    }
}
