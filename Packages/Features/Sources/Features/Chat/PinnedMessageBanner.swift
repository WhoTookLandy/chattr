import SwiftUI
import Observation
import Accounts
import TwitchKit
import Core

/// Holds the active pinned chat message for a channel and tracks local
/// dismissal so dismissing a pin hides it until a different message is pinned
/// (#13).
@MainActor
@Observable
final class PinnedMessageBannerModel {
    private(set) var pinnedMessage: PinnedChatMessage?
    private var dismissedMessageId: String?

    /// Returns the currently visible pinned message, or `nil` if none is
    /// pinned, it was dismissed locally, or its `endsAt` deadline has passed.
    func visibleMessage(now: Date = .now) -> PinnedChatMessage? {
        guard let message = pinnedMessage else { return nil }
        guard dismissedMessageId != message.messageId else { return nil }
        if let endsAt = message.endsAt, endsAt <= now { return nil }
        return message
    }

    func apply(_ message: PinnedChatMessage?) {
        pinnedMessage = message
        if let message, dismissedMessageId != message.messageId {
            // A newly pinned message clears any prior dismissal.
            dismissedMessageId = nil
        }
    }

    func dismiss() {
        dismissedMessageId = pinnedMessage?.messageId
    }

    func expireIfNeeded(now: Date = .now) {
        guard let endsAt = pinnedMessage?.endsAt, endsAt <= now else { return }
        pinnedMessage = nil
    }

    /// Fetches the channel's currently pinned chat message via Helix
    /// (`GET /chat/pins`). Fails silently when the viewer lacks moderator
    /// permission or when offline so non-mods never see an error.
    func refresh(broadcasterId: String, accountUserId: String, accountStore: AccountStore) async {
        guard !broadcasterId.isEmpty, !accountUserId.isEmpty else { return }
        let client = accountStore.client(forUserId: accountUserId)
        do {
            let pinned = try await accountStore.withTokenRefresh(forUserId: accountUserId) {
                try await client.api.fetchPinnedChatMessage(
                    broadcasterID: broadcasterId,
                    moderatorID: accountUserId
                )
            }
            guard !Task.isCancelled else { return }
            apply(pinned)
        } catch {
            // Twitch restricts GET /chat/pins to the broadcaster / moderators
            // with `moderator:read:chat_settings` or `moderator:manage:chat_messages`;
            // fail quietly for regular viewers.
        }
    }
}

/// Dismissible pinned-message banner stacked at the top of `ChatScreen` (#13).
/// Self-contained view so its fetch and observation never re-run `ChatScreen.body`.
struct PinnedMessageBanner: View {
    let channelId: String
    let accountUserId: String
    let accountStore: AccountStore
    let canModerate: Bool

    @AppStorage(ChatAppearance.showPinnedMessagesKey) private var showPinnedMessages = true
    @State private var model = PinnedMessageBannerModel()

    var body: some View {
        let enabled = showPinnedMessages && (canModerate || channelId == accountUserId)
        VStack(spacing: 0) {
            if enabled, let message = model.visibleMessage(), message.broadcasterId == channelId {
                HStack(alignment: .top, spacing: 8) {
                    Image(systemName: "pin.fill")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.secondary)
                        .padding(.top, 2)
                        .accessibilityHidden(true)

                    VStack(alignment: .leading, spacing: 2) {
                        Text(message.senderUserName)
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(.secondary)
                        Text(message.message.text)
                            .font(.subheadline)
                            .lineLimit(3)
                            .foregroundStyle(.primary)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .accessibilityElement(children: .combine)
                    .accessibilityLabel("Pinned message from \(message.senderUserName): \(message.message.text)")

                    Button {
                        withAnimation(.snappy(duration: 0.2)) {
                            model.dismiss()
                        }
                    } label: {
                        Image(systemName: "xmark")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(.secondary)
                            .frame(width: 44, height: 44)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Dismiss pinned message")
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 8)
                .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                .padding(.horizontal, 12)
                .padding(.vertical, 4)
                .task(id: message.endsAt) {
                    guard let deadline = message.endsAt else { return }
                    let delay = deadline.timeIntervalSinceNow
                    if delay > 0 {
                        do { try await Task.sleep(for: .seconds(delay)) }
                        catch { return }
                    }
                    model.expireIfNeeded()
                }
            }
        }
        .task(id: "\(channelId)-\(accountUserId)-\(enabled)") {
            model.apply(nil)
            guard enabled else { return }
            await model.refresh(
                broadcasterId: channelId,
                accountUserId: accountUserId,
                accountStore: accountStore
            )
        }
    }
}
