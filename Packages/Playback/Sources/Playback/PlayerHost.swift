#if os(iOS)
import SwiftUI
import UIKit

/// A slot the engine's video can be shown in. Several can exist at once
/// (the chat header and the mini player during a pop); only the active one
/// (`PlaybackCenter.activeHostID`) holds the view.
public struct PlayerHost: View {
    public let center: PlaybackCenter
    @State private var id = UUID()

    public init(center: PlaybackCenter) {
        self.center = center
    }

    public var body: some View {
        PlayerHostRepresentable(
            center: center,
            isActive: center.activeHostID == id,
            revision: center.hostRevision
        )
        .onAppear { center.claim(id) }
        .onDisappear { center.release(id) }
    }
}

private struct PlayerHostRepresentable: UIViewRepresentable {
    public let center: PlaybackCenter
    public let isActive: Bool
    public let revision: Int

    public func makeUIView(context: Context) -> UIView {
        let container = UIView()
        container.backgroundColor = .clear
        container.clipsToBounds = true
        return container
    }

    public func updateUIView(_ container: UIView, context: Context) {
        guard isActive, let engineView = center.engine?.view else { return }
        if engineView.superview !== container {
            engineView.removeFromSuperview()
            engineView.frame = container.bounds
            engineView.autoresizingMask = [.flexibleWidth, .flexibleHeight]
            container.addSubview(engineView)
        }
    }
}
#endif
