#if os(iOS)
import UIKit
import AVFoundation

@MainActor
public final class NativeStreamEngine: StreamEngine {
    public let view: UIView
    public let kind = StreamEngineKind.native
    private let playerView = NativePlayer.PlayerLayerView()
    private let coordinator: NativePlayer.Coordinator
    private let controller: StreamPlayerController
    private var tapGesture: UITapGestureRecognizer?
    private var swipeGesture: UISwipeGestureRecognizer?

    public var wasPlayingJustNow: Bool {
        coordinator.wasPlayingJustNow
    }

    public init(
        login: String,
        audioOnly: Bool,
        quality: PlayerQuality,
        allowsPictureInPicture: Bool = true,
        controller: StreamPlayerController,
        resolver: any StreamPlaylistResolving = TwitchHLS.Resolver()
    ) {
        self.controller = controller
        coordinator = NativePlayer.Coordinator(
            controller: controller,
            resolver: resolver,
            allowsPictureInPicture: allowsPictureInPicture
        )
        view = playerView
        playerView.backgroundColor = .clear
        playerView.playerLayer.videoGravity = .resizeAspect

        if allowsPictureInPicture {
            installInteraction()
        }

        controller.engine = self
        coordinator.load(login: login, audioOnly: audioOnly, quality: quality, into: playerView)
    }

    public func pausePlayback() {
        controller.avPlayer?.pause()
    }

    public func resumePlayback() {
        controller.resumeNativePlayer()
    }

    public func setMuted(_ muted: Bool) {
        guard let player = controller.avPlayer else { return }
        if player.isMuted != muted {
            player.isMuted = muted
        }
    }

    public func setVolume(_ volume: Float) {
        controller.avPlayer?.volume = volume
    }

    public func togglePictureInPicture() {
        guard let pip = controller.pictureInPicture else { return }
        if pip.isPictureInPictureActive {
            pip.stopPictureInPicture()
        } else {
            pip.startPictureInPicture()
        }
    }

    public func enterFullscreen() {
        controller.presentNativeFullscreen()
    }

    public func applyQuality(_ quality: PlayerQuality) {
        if let item = controller.avPlayer?.currentItem {
            controller.applyQualityLimits(to: item)
        }
    }

    public func setAudioOnly(_ audioOnly: Bool, quality: PlayerQuality) {
        coordinator.setAudioOnly(audioOnly, quality: quality)
    }

    public func setLowLatency(_ enabled: Bool) {
        coordinator.setLowLatency(enabled)
    }

    public func setInteractive(_ interactive: Bool) {
        if interactive {
            installInteraction()
            coordinator.setAllowsPictureInPicture(true)
        } else {
            removeInteraction()
            coordinator.setAllowsPictureInPicture(false)
        }
    }

    public func handleMediaServicesReset() {
        coordinator.handleMediaServicesReset()
    }

    public func teardown() {
        if controller.engine === self {
            controller.engine = nil
        }
        removeInteraction()
        coordinator.teardown()
        playerView.playerLayer.player = nil
        playerView.removeFromSuperview()
    }

    private func installInteraction() {
        controller.hostView = playerView
        if tapGesture == nil, swipeGesture == nil {
            let tap = UITapGestureRecognizer(target: coordinator, action: #selector(NativePlayer.Coordinator.tapped))
            let swipe = UISwipeGestureRecognizer(target: coordinator, action: #selector(NativePlayer.Coordinator.swipedDown))
            swipe.direction = .down
            tap.require(toFail: swipe)
            playerView.addGestureRecognizer(swipe)
            playerView.addGestureRecognizer(tap)
            tapGesture = tap
            swipeGesture = swipe
        }
    }

    private func removeInteraction() {
        if controller.hostView === playerView {
            controller.hostView = nil
        }
        if let tap = tapGesture {
            playerView.removeGestureRecognizer(tap)
            tapGesture = nil
        }
        if let swipe = swipeGesture {
            playerView.removeGestureRecognizer(swipe)
            swipeGesture = nil
        }
    }
}
#endif
