import Observation
import ChatModel
import TwitchKit

/// Registry-owned, per-account mirror of the chat transport's connection
/// state. `@Observable` so a `ChatScreen` reading it re-renders its
/// connection pill when the socket drops or recovers.
///
/// Keyed per *account* (not per channel) because one WebSocket per account is
/// shared by all that account's open channels — they all reflect the same
/// connection state.
@MainActor
@Observable
public final class ConnectionStatusStore {
    /// Platform-neutral connection state preferred by UI layers.
    public private(set) var connectionState: ChatConnectionState = .connecting

    /// Latest state from `EventSubClient.connectionState`. Starts optimistic at
    /// `.connecting` (matches what the client emits on its initial connect),
    /// so the pill stays hidden on a normal cold start.
    public private(set) var state: ConnectionState = .connecting

    public init() {}

    func update(_ newState: ConnectionState) {
        state = newState
        connectionState = ChatConnectionState(newState)
    }
}
