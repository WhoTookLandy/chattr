#if os(iOS)
import AVFoundation
import Core
import os

private let logger = AppLogger.make("Features.PlaybackAudioSession")

/// Snapshot of one audio client's current needs, sent across actors to
/// `PlaybackAudioSession` for aggregate category arbitration.
public struct AudioSessionClientState: Equatable, Sendable {
    /// Any native `AVPlayer` is loaded or loading (paused/held slots still
    /// count while their `AVPlayer` exists; unloaded slots do not).
    public var hasActiveNative: Bool = false
    /// At least one native `AVPlayer` is currently audible (not muted,
    /// volume > 0, not paused, not held).
    public var hasAudibleNative: Bool = false
    /// Primary `WKWebView` video is actively playing with sound (foreground
    /// or continuing in background system PiP).
    public var hasAudibleWeb: Bool = false

    public init(
        hasActiveNative: Bool = false,
        hasAudibleNative: Bool = false,
        hasAudibleWeb: Bool = false
    ) {
        self.hasActiveNative = hasActiveNative
        self.hasAudibleNative = hasAudibleNative
        self.hasAudibleWeb = hasAudibleWeb
    }

    public static let inactive = AudioSessionClientState()
}

/// Identifies each subsystem that participates in `PlaybackAudioSession`
/// arbitration so neither can tear down the session out from under the other.
public enum AudioSessionClientID: Hashable, Sendable {
    case playback
    case homePreview
}

/// Desired `AVAudioSession` action derived from all active clients.
public enum AudioSessionAction: Equatable, Sendable {
    case deactivate
    case activate(mixable: Bool)
}

/// Synchronous abstraction over `AVAudioSession` I/O, invoked strictly in FIFO
/// order on `PlaybackAudioSession`'s single serial queue so state updates can
/// never overtake each other.
public protocol PlaybackAudioSessionDriver: Sendable {
    func apply(_ action: AudioSessionAction, force: Bool, inBackground: Bool)
    func invalidate()
}

/// The app's audio session arbiter.
///
/// Both snapshot updates and `AVAudioSession` I/O execute sequentially on one
/// serial queue (off the main actor), preserving exact FIFO ordering.
///
/// `HighlightSoundPlayer` intentionally stays outside this arbiter;
/// `SystemDriver` always compares against the live `AVAudioSession.sharedInstance()`
/// category so external `.ambient` changes are re-asserted cleanly.
public final class PlaybackAudioSession: @unchecked Sendable {
    // @unchecked: `clients` and all `driver` calls are serialized on `queue`.

    public static let shared = PlaybackAudioSession()

    private let driver: any PlaybackAudioSessionDriver
    private let queue = DispatchQueue(label: "com.andrewbeshay.chattr.playback-audio", qos: .userInitiated)
    private var clients: [AudioSessionClientID: AudioSessionClientState] = [:]
    /// Live background flag updated synchronously from the main actor on
    /// `didEnterBackground` / `willEnterForeground` and read on `queue` at the
    /// moment `driver.apply` runs, so every client (including Home preview
    /// fallbacks and queued `willResignActive` reconciles) observes the latest
    /// background state without race windows.
    private let backgroundFlag = OSAllocatedUnfairLock(initialState: false)

    init(driver: any PlaybackAudioSessionDriver = SystemDriver()) {
        self.driver = driver
    }

    public func setInBackground(_ inBackground: Bool) {
        backgroundFlag.withLock { $0 = inBackground }
    }

    /// Pure decision function over the union of all registered clients.
    ///
    /// Decision table:
    /// 1. No active native players → `.deactivate`
    /// 2. Active native players, none audible → `.activate(mixable: true)`
    /// 3. Audible native player(s), no audible web primary → `.activate(mixable: false)` (exclusive; owns Lock Screen Now Playing)
    /// 4. Audible native player(s) + audible web primary → `.activate(mixable: true)` (coexists with WebKit media process)
    public static func resolveAction(for clients: [AudioSessionClientID: AudioSessionClientState]) -> AudioSessionAction {
        let hasActiveNative = clients.values.contains { $0.hasActiveNative }
        guard hasActiveNative else { return .deactivate }
        let hasAudibleNative = clients.values.contains { $0.hasAudibleNative }
        guard hasAudibleNative else { return .activate(mixable: true) }
        let hasAudibleWeb = clients.values.contains { $0.hasAudibleWeb }
        return .activate(mixable: hasAudibleWeb)
    }

    /// Updates `client`'s state and applies the resulting `AVAudioSession`
    /// action synchronously on the serial queue, returning once applied.
    public func updateClient(
        _ client: AudioSessionClientID,
        state: AudioSessionClientState,
        force: Bool = false,
        inBackground: Bool = false
    ) async {
        await withCheckedContinuation { (continuation: CheckedContinuation<Void, Never>) in
            queue.async {
                self.applyLocked(client: client, state: state, force: force, inBackground: inBackground)
                continuation.resume()
            }
        }
    }

    /// Enqueues a client state update and driver application on the same
    /// serial queue in strict FIFO order without blocking the caller.
    public func updateClientAsync(
        _ client: AudioSessionClientID,
        state: AudioSessionClientState,
        force: Bool = false,
        inBackground: Bool = false
    ) {
        queue.async {
            self.applyLocked(client: client, state: state, force: force, inBackground: inBackground)
        }
    }

    /// Media services were reset: invalidate on the serial queue so subsequent
    /// activations force a fresh category/active configuration.
    public func invalidate() {
        queue.async {
            self.driver.invalidate()
        }
    }

    private func applyLocked(
        client: AudioSessionClientID,
        state: AudioSessionClientState,
        force: Bool,
        inBackground: Bool
    ) {
        if state == .inactive {
            clients[client] = nil
        } else {
            clients[client] = state
        }
        let effectiveInBackground = inBackground || backgroundFlag.withLock { $0 }
        let resolved = Self.resolveAction(for: clients)
        driver.apply(resolved, force: force, inBackground: effectiveInBackground)
    }

    // MARK: - Legacy single-stream shims

    public func activate(muted: Bool, force: Bool = false) async {
        await updateClient(
            .playback,
            state: AudioSessionClientState(hasActiveNative: true, hasAudibleNative: !muted, hasAudibleWeb: false),
            force: force
        )
    }

    public func setMuted(_ muted: Bool) {
        updateClientAsync(
            .playback,
            state: AudioSessionClientState(hasActiveNative: true, hasAudibleNative: !muted, hasAudibleWeb: false)
        )
    }

    public func deactivate() {
        updateClientAsync(.playback, state: .inactive)
    }

    // MARK: - System AVAudioSession driver

    public final class SystemDriver: PlaybackAudioSessionDriver, @unchecked Sendable {
        // @unchecked: always called exclusively on `PlaybackAudioSession.queue`.
        private var isActive = false

        public func apply(_ action: AudioSessionAction, force: Bool, inBackground: Bool) {
            switch action {
            case .deactivate:
                performDeactivate()
            case .activate(let mixable):
                performConfigure(mixable: mixable, forceActivate: force, inBackground: inBackground)
            }
        }

        public func invalidate() {
            isActive = false
        }

        private func performDeactivate() {
            guard isActive else { return }
            isActive = false
            do {
                try AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
                logger.notice("Audio session deactivated")
            } catch {
                logger.warning("Audio session deactivation failed: \(error.localizedDescription, privacy: .public)")
            }
        }

        private func performConfigure(mixable: Bool, forceActivate: Bool, inBackground: Bool) {
            let session = AVAudioSession.sharedInstance()
            // Never attempt a mixable → exclusive upgrade while the app is
            // already in the background: iOS rejects exclusive activation from
            // background (`CannotStartPlaying`) or interrupts playing players.
            let alreadyActiveMixable = isActive
                && session.category == .playback
                && session.categoryOptions.contains(.mixWithOthers)
            let effectiveMixable = (inBackground && !mixable && alreadyActiveMixable) ? true : mixable
            let options: AVAudioSession.CategoryOptions = effectiveMixable ? [.mixWithOthers] : []
            do {
                let needsCategory = session.category != .playback
                    || session.mode != .moviePlayback
                    || session.categoryOptions != options
                if needsCategory {
                    try session.setCategory(.playback, mode: .moviePlayback, options: options)
                    logger.notice("Audio session category → .playback mixable=\(effectiveMixable) bg=\(inBackground)")
                }
                if forceActivate || !isActive || needsCategory {
                    try session.setActive(true)
                    isActive = true
                    logger.notice("Audio session activated mixable=\(effectiveMixable) force=\(forceActivate) bg=\(inBackground)")
                }
            } catch {
                logger.warning("Audio session setup failed (mixable=\(effectiveMixable) bg=\(inBackground)): \(error.localizedDescription, privacy: .public)")
            }
        }
    }
}
#endif
