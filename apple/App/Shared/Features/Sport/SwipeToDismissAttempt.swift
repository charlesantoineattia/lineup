#if os(iOS)
import SwiftUI
import UIKit

extension View {
    /// Runs `attempt` when the sheet around this view is swiped down while
    /// `interactiveDismissDisabled` holds it (DESIGN §3.2: a dirty form asks "Abandonner les
    /// modifications ?"). SwiftUI has no hook for it; UIKit reports it to the presentation
    /// controller's delegate, so a proxy is put in front of SwiftUI's delegate and forwards
    /// everything else to it.
    func onSwipeToDismissAttempt(_ attempt: @escaping @MainActor () -> Void) -> some View {
        background(SwipeToDismissAttemptReader(attempt: attempt).frame(width: 0, height: 0).accessibilityHidden(true))
    }
}

private struct SwipeToDismissAttemptReader: UIViewControllerRepresentable {
    let attempt: @MainActor () -> Void

    func makeUIViewController(context: Context) -> ReaderController {
        ReaderController(attempt: attempt)
    }

    func updateUIViewController(_ controller: ReaderController, context: Context) {
        controller.attempt = attempt
        controller.install()
    }

    final class ReaderController: UIViewController {
        var attempt: @MainActor () -> Void
        private var proxy: DelegateProxy?

        init(attempt: @escaping @MainActor () -> Void) {
            self.attempt = attempt
            super.init(nibName: nil, bundle: nil)
        }

        @available(*, unavailable)
        required init?(coder: NSCoder) { fatalError("init(coder:) is not used") }

        override func viewDidAppear(_ animated: Bool) {
            super.viewDidAppear(animated)
            install()
        }

        /// The nearest presentation controller is the sheet's.
        func install() {
            guard let controller = presentationController else { return }
            if let proxy, controller.delegate === proxy { return }
            let proxy = DelegateProxy(original: controller.delegate) { [weak self] in self?.attempt() }
            self.proxy = proxy
            controller.delegate = proxy
        }
    }

    final class DelegateProxy: NSObject, UIAdaptivePresentationControllerDelegate {
        weak var original: UIAdaptivePresentationControllerDelegate?
        let attempt: @MainActor () -> Void

        init(original: UIAdaptivePresentationControllerDelegate?, attempt: @escaping @MainActor () -> Void) {
            self.original = original
            self.attempt = attempt
        }

        func presentationControllerDidAttemptToDismiss(_ presentationController: UIPresentationController) {
            original?.presentationControllerDidAttemptToDismiss?(presentationController)
            MainActor.assumeIsolated { attempt() }
        }

        override func responds(to selector: Selector!) -> Bool {
            super.responds(to: selector) || (original?.responds(to: selector) ?? false)
        }

        override func forwardingTarget(for selector: Selector!) -> Any? {
            original?.responds(to: selector) == true ? original : super.forwardingTarget(for: selector)
        }
    }
}
#endif
