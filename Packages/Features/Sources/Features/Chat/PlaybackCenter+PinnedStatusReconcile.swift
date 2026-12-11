#if os(iOS)
import Foundation
import Playback

extension PlaybackCenter {
    /// Checks fresh foreground status readings for every pinned channel.
    /// Missing entries or unpolled channels are ignored; only two distinct
    /// `fetchedAt` offline readings confirm that a pinned channel went offline
    /// (works even for unloaded slots or pins created without `TwitchStream`).
    func reconcilePinnedStatuses(statusStore: ChannelStatusStore, follows: FollowsStore?) {
        guard !pinnedAudio.isEmpty else { return }
        var toUnpin: [String] = []
        for slot in pinnedAudio {
            let channelId = slot.channel.channelId
            guard let status = statusStore.statuses[channelId],
                  status.fetchedAt != .distantPast
            else { continue }

            if let live = statusStore.liveStream(for: channelId, follows: follows) {
                slot.noteLive(live)
                if slot.title != live.title { slot.title = live.title }
            } else if slot.pinnedOfflineReadingConfirmed(at: status.fetchedAt) {
                toUnpin.append(channelId)
            }
        }
        for channelId in toUnpin {
            unpinBackgroundAudio(channelId: channelId)
        }
    }
}
#endif
