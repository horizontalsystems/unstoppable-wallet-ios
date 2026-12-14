import SwiftUI
import UIKit

/// Keeps UIKit from animating the text of a single-line SwiftUI `TextField` to its end when the field takes focus.
///
/// The first time a field takes focus after its text changed, UIKit scrolls an overflowing text to the caret at the end
/// with an animation of about 0.3 s, and the text is seen running. UIKit posts `textDidBeginEditingNotification` from
/// inside `becomeFirstResponder`, before the focused field is drawn: the scroller puts the text at its end there,
/// without an animation, and UIKit has nothing left to scroll. The field is the `UITextField` laid out over the anchor
/// that `TextFieldEndScroller.Anchor` places behind it, to within rounding. Where UIKit's field differs from what this
/// expects (no scroll view inside it, a text not measured yet), nothing changes and UIKit's own scroll stays.
@MainActor
final class TextFieldEndScroller: NSObject {
    /// Frames whose origin and size each differ by less than this are the same frame (rounding)
    private static let frameTolerance: CGFloat = 1

    private weak var anchorView: UIView?
    private var isObserving = false

    /// Called by the anchor. Only a scroller in use observes: one made by a view's re-init and dropped never does
    private func attach(_ view: UIView) {
        anchorView = view

        guard !isObserving else {
            return
        }

        isObserving = true

        // a selector observer is removed with the scroller
        NotificationCenter.default.addObserver(
            self,
            selector: #selector(textFieldDidBeginEditing(_:)),
            name: UITextField.textDidBeginEditingNotification,
            object: nil
        )
    }

    @objc private func textFieldDidBeginEditing(_ notification: Notification) {
        guard let textField = notification.object as? UITextField, isAnchored(textField) else {
            return
        }

        // the field's editor is a scroll view whose content is as wide as the text; a text not measured yet is left
        // to UIKit
        guard let editor = textField.subviews.first(where: { $0 is UIScrollView }) as? UIScrollView,
              editor.contentSize.width > 0
        else {
            return
        }

        let end = max(0, editor.contentSize.width - editor.bounds.width)

        if editor.contentOffset.x != end {
            editor.setContentOffset(CGPoint(x: end, y: editor.contentOffset.y), animated: false)
        }
    }

    private func isAnchored(_ textField: UITextField) -> Bool {
        guard let anchorView, let window = anchorView.window, textField.window === window else {
            return false
        }

        let anchorFrame = anchorView.convert(anchorView.bounds, to: window)
        let fieldFrame = textField.convert(textField.bounds, to: window)

        return Self.isClose(anchorFrame.minX, fieldFrame.minX)
            && Self.isClose(anchorFrame.minY, fieldFrame.minY)
            && Self.isClose(anchorFrame.width, fieldFrame.width)
            && Self.isClose(anchorFrame.height, fieldFrame.height)
    }

    private static func isClose(_ lhs: CGFloat, _ rhs: CGFloat) -> Bool {
        abs(lhs - rhs) < frameTolerance
    }
}

extension TextFieldEndScroller {
    /// An empty view in the field's background, sharing its frame; the scroller finds the field's `UITextField` by
    /// matching this frame
    struct Anchor: UIViewRepresentable {
        let scroller: TextFieldEndScroller

        func makeUIView(context _: Context) -> UIView {
            let view = UIView()
            view.isUserInteractionEnabled = false
            view.isAccessibilityElement = false
            return view
        }

        func updateUIView(_ view: UIView, context _: Context) {
            scroller.attach(view)
        }
    }
}
