import Foundation
import Core
import ChatModel

/// Platform-neutral outcome of sending a chat message through a `ChatTransport`.
public struct ChatSendReceipt: Sendable, Equatable {
    public let messageId: String
    public let isSent: Bool
    public let dropReasonMessage: String?

    public init(messageId: String, isSent: Bool, dropReasonMessage: String? = nil) {
        self.messageId = messageId
        self.isSent = isSent
        self.dropReasonMessage = dropReasonMessage
    }
}

/// Platform seam for a channel chat session's network transport.
///
/// Twitch's `ChannelSession` speaks EventSub + Helix today; future platforms
/// (such as Kick or YouTube) implement this contract so session lifecycle,
/// history merging, and `ChatModel` normalization stay platform-agnostic.
public protocol ChatTransport: Sendable {
    var platform: ChatPlatform { get }
    var channelId: String { get }

    func start() async throws
    func stop() async
    func sendMessage(text: String, replyToMessageId: String?) async throws -> ChatSendReceipt
}
