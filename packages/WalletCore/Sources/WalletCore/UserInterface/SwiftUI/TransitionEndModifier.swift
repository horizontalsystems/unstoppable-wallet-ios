import SwiftUI
import UIKit

/// Runs `action` once, when the screen is shown and the transition that shows it has finished: the push, or the
/// presentation of the sheet it is in, has ended, not merely started. Without a running transition (animations off)
/// it runs right after appearing. A transition that ends with the screen gone, such as a cancelled push, does not
/// run it.
struct TransitionEndModifier: ViewModifier {
    let action: () -> Void

    func body(content: Content) -> some View {
        content.background(TransitionEndProbe(action: action))
    }
}

extension View {
    func onTransitionEnd(perform action: @escaping () -> Void) -> some View {
        modifier(TransitionEndModifier(action: action))
    }
}

/// An invisible child view controller: UIKit forwards the hosting screen's appearance to it, and its
/// `transitionCoordinator` is the one of the navigation or presentation transition the screen is part of. A presented
/// sheet's screens get `viewDidAppear` once its presentation animation has ended
private struct TransitionEndProbe: UIViewControllerRepresentable {
    let action: () -> Void

    func makeUIViewController(context _: Context) -> TransitionEndProbeController {
        let controller = TransitionEndProbeController()
        controller.action = action
        return controller
    }

    func updateUIViewController(_ controller: TransitionEndProbeController, context _: Context) {
        controller.action = action
    }
}

private final class TransitionEndProbeController: UIViewController {
    var action: (() -> Void)?
    private var hasRun = false

    override func loadView() {
        view = UIView()
        view.isUserInteractionEnabled = false
    }

    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)

        guard !hasRun else {
            return
        }

        // appearance can reach a child while the parent's transition still runs: wait for that transition's end
        guard let coordinator = transitionCoordinator else {
            runIfShownLater()
            return
        }

        // cancelled or not, what counts is whether the screen is still in the window once the transition is over
        let queued = coordinator.animate(alongsideTransition: nil) { [weak self] _ in
            self?.runIfShownLater()
        }

        if !queued {
            runIfShownLater()
        }
    }

    /// Off the current pass: the action may write SwiftUI state, such as a focus, which must not change inside an
    /// update. The once-only flag keeps it to one run when more than one path gets here.
    private func runIfShownLater() {
        DispatchQueue.main.async { [weak self] in
            self?.runIfShown()
        }
    }

    private func runIfShown() {
        guard !hasRun, viewIfLoaded?.window != nil else {
            return
        }

        hasRun = true
        action?()
    }
}
