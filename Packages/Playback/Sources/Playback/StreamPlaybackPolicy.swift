import Foundation
import TwitchKit

/// What a chat page's stream header asks of the primary stage player
/// (`PlaybackCenter.primary`): play this page's stream, stop the primary
/// stream, or leave it alone. Never touches `pinnedAudio` slots.
///
/// Decided from the page's state alone, every input passed in, so the rules
/// can be tested without a view, a player or a status store.
public struct StreamPlaybackPolicy: Equatable {
    /// What the player has loaded, as seen from this page.
    public enum Playing: Equatable {
        case nothing
        case thisChannel
        case anotherChannel
        /// This page's channel is currently pinned in `PlaybackCenter.pinnedAudio`.
        case pinnedAudio
    }

    /// `PlaybackCenter.play`'s arguments for this page's stream.
    public struct PlayRequest: Equatable {
        public let stream: TwitchStream
        public let native: Bool
        public let audioOnly: Bool
        public let quality: PlayerQuality

        public init(stream: TwitchStream, native: Bool, audioOnly: Bool, quality: PlayerQuality) {
            self.stream = stream
            self.native = native
            self.audioOnly = audioOnly
            self.quality = quality
        }
    }

    public enum Decision: Equatable {
        case play(PlayRequest)
        case stop
        /// This page's stream is playing and the status reading taken at
        /// `readingAt` leaves it out: stop only if the player confirms it
        /// (`PlaybackCenter.offlineReadingConfirmed(at:)`).
        case stopIfOfflineConfirmed(readingAt: Date)
        case leaveAlone
    }

    /// This is the page centered in the pager.
    public var isActivePage: Bool
    /// The shared "show video" preference (`StreamHeaderView.expandedKey`).
    public var isExpanded: Bool
    /// What the status polls say right now; nil when they say offline, or nothing yet.
    public var liveStream: TwitchStream?
    /// When this channel's status was fetched; nil until it has loaded.
    public var statusFetchedAt: Date?
    public var audioOnly: Bool
    /// Settings → Native Video Player.
    public var prefersNativePlayer: Bool
    public var quality: PlayerQuality
    /// `PlayerSettings.isNativePlaybackEnabled`, the native path's kill switch.
    public var isNativePlaybackEnabled: Bool
    /// `StreamPlayerController.nativeFailed`.
    public var nativeFailed: Bool
    public var playing: Playing
    /// Whether an existing primary stream is currently loaded (relevant when
    /// `playing == .pinnedAudio` and another channel was primary).
    public var hasOtherPrimaryPlaying: Bool = false
    /// Preserves system PiP when swiping onto a pinned channel while another
    /// channel's primary video is floating in PiP.
    public var isPrimaryInPictureInPicture: Bool = false

    public init(
        isActivePage: Bool,
        isExpanded: Bool,
        liveStream: TwitchStream?,
        statusFetchedAt: Date?,
        audioOnly: Bool,
        prefersNativePlayer: Bool,
        quality: PlayerQuality,
        isNativePlaybackEnabled: Bool,
        nativeFailed: Bool,
        playing: Playing,
        hasOtherPrimaryPlaying: Bool = false,
        isPrimaryInPictureInPicture: Bool = false
    ) {
        self.isActivePage = isActivePage
        self.isExpanded = isExpanded
        self.liveStream = liveStream
        self.statusFetchedAt = statusFetchedAt
        self.audioOnly = audioOnly
        self.prefersNativePlayer = prefersNativePlayer
        self.quality = quality
        self.isNativePlaybackEnabled = isNativePlaybackEnabled
        self.nativeFailed = nativeFailed
        self.playing = playing
        self.hasOtherPrimaryPlaying = hasOtherPrimaryPlaying
        self.isPrimaryInPictureInPicture = isPrimaryInPictureInPicture
    }

    public var decision: Decision {
        // Only the active page acts (pages leaving — swiped away or popped —
        // do nothing, so a popped chat's stream carries on into the mini player).
        guard isActivePage else { return .leaveAlone }

        // Swiping onto a channel already pinned in background audio must never
        // spawn a duplicate engine. Stop any non-PiP primary video so nothing
        // decodes invisibly off-screen or holds the screen awake; the pinned
        // channel stays audible in `pinnedAudio` with a 1-tap Show Video action.
        if playing == .pinnedAudio {
            if hasOtherPrimaryPlaying, !isPrimaryInPictureInPicture {
                return .stop
            }
            return .leaveAlone
        }

        if isExpanded, let liveStream {
            return .play(PlayRequest(
                stream: liveStream,
                native: prefersNativePlayer || audioOnly,
                audioOnly: audioOnly,
                quality: quality
            ))
        }
        // Waits for the status so a not-yet-loaded one doesn't kill the
        // stream the mini player handed back.
        guard let statusFetchedAt, playing != .nothing else { return .leaveAlone }
        // One poll that leaves this (playing) stream out doesn't stop it; a
        // second one does.
        if isExpanded, playing == .thisChannel {
            return .stopIfOfflineConfirmed(readingAt: statusFetchedAt)
        }
        // Video hidden here, or this channel is offline: stop primary only.
        return .stop
    }

    /// Whether listen-only is what this page actually gets.
    public var isAudioOnlyInEffect: Bool {
        Self.audioOnlyInEffect(
            audioOnly: audioOnly,
            nativePlaybackEnabled: isNativePlaybackEnabled,
            nativeFailed: nativeFailed
        )
    }

    public static func audioOnlyInEffect(
        audioOnly: Bool,
        nativePlaybackEnabled: @autoclosure () -> Bool,
        nativeFailed: @autoclosure () -> Bool
    ) -> Bool {
        audioOnly && nativePlaybackEnabled() && !nativeFailed()
    }
}
