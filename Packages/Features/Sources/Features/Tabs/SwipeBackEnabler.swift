#if os(iOS)
import SwiftUI
import UIKit

/// Restores the edge swipe-back gesture while the navigation bar is hidden
/// (UIKit's default pop-gesture delegate refuses to begin without a visible
/// bar).
///
/// Scoped to the chat screen: our delegate is swapped in when the chat
/// appears and the ORIGINAL delegate is put back when it disappears, so
/// Home and every other screen keep UIKit's stock behaviour.
struct SwipeBackEnabler: UIViewControllerRepresentable {
    func makeUIViewController(context: Context) -> Controller { Controller() }
    func updateUIViewController(_ controller: Controller, context: Context) {}

    final class Controller: UIViewController {
        private let popDelegate = PopGestureDelegate()
        private weak var originalDelegate: (any UIGestureRecognizerDelegate)?
        private weak var installedOn: UIGestureRecognizer?

        override func viewDidAppear(_ animated: Bool) {
            super.viewDidAppear(animated)
            guard let nav = navigationController,
                  let gesture = nav.interactivePopGestureRecognizer,
                  gesture.delegate !== popDelegate
            else { return }
            originalDelegate = gesture.delegate
            popDelegate.navigationController = nav
            gesture.delegate = popDelegate
            installedOn = gesture
        }

        override func viewWillDisappear(_ animated: Bool) {
            super.viewWillDisappear(animated)
            restore()
        }

        private func restore() {
            guard let gesture = installedOn, gesture.delegate === popDelegate else { return }
            gesture.delegate = originalDelegate
            installedOn = nil
        }
    }

    final class PopGestureDelegate: NSObject, UIGestureRecognizerDelegate {
        weak var navigationController: UINavigationController?

        func gestureRecognizerShouldBegin(_ gestureRecognizer: UIGestureRecognizer) -> Bool {
            guard let nav = navigationController else { return false }
            return nav.viewControllers.count > 1 && nav.transitionCoordinator == nil
        }
    }
}
#endif
