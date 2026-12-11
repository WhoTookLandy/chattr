#if os(iOS)
import CoreGraphics

/// The video tile's resting widths (16:9). Pinching snaps to the nearest.
public enum MiniPlayerSize: String, CaseIterable {
    case small, medium, large

    public static let storageKey = "chattr.miniPlayer.size"

    public var width: CGFloat {
        switch self {
        case .small: 160
        case .medium: 208
        case .large: 288
        }
    }

    /// The size whose width is closest to `width`.
    public static func nearest(to width: CGFloat) -> MiniPlayerSize {
        allCases.min { abs($0.width - width) < abs($1.width - width) } ?? .medium
    }
}
#endif
