#if os(iOS)
import UIKit
import WebKit

@MainActor
public final class WebStreamEngine: StreamEngine {
    public let view: UIView
    public let kind = StreamEngineKind.web
    private let webView: WKWebView
    private let coordinator: TwitchWebPlayer.Coordinator

    /// `reusing`: the web view of the web engine this one replaces
    /// (`releaseWebView()`), navigated to `login` instead of a new one
    /// being built. The startup sequence is the same either way: a new
    /// coordinator, `beginWebEngineLoad`, then the page's first report.
    public init(login: String, controller: StreamPlayerController, reusing recycled: WKWebView? = nil) {
        coordinator = TwitchWebPlayer.Coordinator(controller: controller)
        // Loads paused when the user paused or a hold is out — the page
        // never autoplays against intent (`StreamPlayerController.noteDidPlay`).
        // Play/pause made while it loads are applied once it reports ready
        // (`StreamPlayerController.noteEngineReady`).
        let autoplay = controller.beginWebEngineLoad()
        if let recycled {
            TwitchWebPlayer.navigate(
                recycled,
                to: login,
                autoplay: autoplay,
                muted: controller.startsMuted,
                coordinator: coordinator
            )
            webView = recycled
        } else {
            webView = TwitchWebPlayer.makeWebView(
                login: login,
                autoplay: autoplay,
                muted: controller.startsMuted,
                coordinator: coordinator
            )
        }
        view = webView
        controller.webView = webView
        controller.engine = self
    }

    public func pausePlayback() {
        evaluate("pause")
    }

    public func resumePlayback() {
        evaluate("play")
    }

    public func setMuted(_ muted: Bool) {
        evaluate("setMuted", arguments: muted ? "true" : "false")
    }

    public func togglePictureInPicture() {
        evaluate("pip")
    }

    public func enterFullscreen() {
        evaluate("fullscreen")
    }

    private func evaluate(_ command: String, arguments: String = "") {
        webView.evaluateJavaScript(StreamPlayerController.webCommandJS(command, arguments: arguments))
    }

    public func teardown() {
        if coordinator.controller.engine === self {
            coordinator.controller.engine = nil
        }
        coordinator.controller.webView = nil
        TwitchWebPlayer.teardown(webView)
    }

    /// Ends this page like `teardown`, but keeps the web view for the next
    /// channel's engine (`init(login:controller:reusing:)`). This engine is
    /// done after it.
    public func releaseWebView() -> WKWebView {
        if coordinator.controller.engine === self {
            coordinator.controller.engine = nil
        }
        coordinator.controller.webView = nil
        TwitchWebPlayer.quiesce(webView)
        return webView
    }
}
#endif
