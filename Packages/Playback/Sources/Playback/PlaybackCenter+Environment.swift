#if os(iOS)
import SwiftUI

private struct PlaybackCenterKey: EnvironmentKey {
    public static let defaultValue: PlaybackCenter? = nil
}

public extension EnvironmentValues {
    public var playback: PlaybackCenter? {
        get { self[PlaybackCenterKey.self] }
        set { self[PlaybackCenterKey.self] = newValue }
    }
}
#endif
