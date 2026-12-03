import SwiftUI

/// How long the `cards` block takes to fade out when the keyboard starts to rise: well under the keyboard's own show
/// animation, so the block is gone before the keyboard's translucent background reaches it
private let cardsFadeOutDuration: TimeInterval = 0.1

/// The content of a vertical ScrollView inside a BottomFloatingWrapper. Its `cards` block sits at the bottom of
/// the area above the bottom container (keyboard down) while everything fits, and follows `content` in normal
/// scroll flow once it does not. When the keyboard starts to rise the block fades out quickly but keeps its place and
/// size, so nothing moves while the keyboard covers it. Once the keyboard has finished showing, the block is no longer
/// drawn and the content takes its natural height, in one step with no animation. As soon as the keyboard starts to
/// leave, the block and the resting min height are back, fully visible and with no animation, so the keyboard
/// uncovers them as it slides down.
/// `hasCards` tells whether there is a block at all, since an empty builder cannot be detected.
struct BottomAnchoredScrollContent<Content: View, Cards: View>: View {
    private let hasCards: Bool
    private let content: Content
    private let cards: Cards

    @Environment(\.bottomFloatingRestingHeight) private var restingHeight
    @Environment(\.bottomFloatingKeyboard) private var keyboard

    init(hasCards: Bool, @ViewBuilder content: () -> Content, @ViewBuilder cards: () -> Cards) {
        self.hasCards = hasCards
        self.content = content()
        self.cards = cards()
    }

    private var keyboardShown: Bool {
        keyboard == .shown
    }

    private var cardsVisible: Bool {
        keyboard == .absent
    }

    /// Whether the block is in the layout; it can be there while transparent (`cardsVisible` is `false`)
    private var cardsInLayout: Bool {
        hasCards && !keyboardShown
    }

    var body: some View {
        // `content` and the block keep their natural height: under the min height the stack shares the proposed height
        // among its children, and a part that can give way vertically (a text that scales down) would be offered less
        // than it needs even when everything fits. Only the spacer takes up the difference; when they do not fit, the
        // stack grows past the min height and scrolls
        VStack(spacing: 0) {
            content
                .fixedSize(horizontal: false, vertical: true)

            Spacer(minLength: 0)

            if cardsInLayout {
                VStack(spacing: .margin12) {
                    cards
                }
                .fixedSize(horizontal: false, vertical: true)
                .padding(.top, .margin16)
                .padding(.horizontal, .margin16)
                .opacity(cardsVisible ? 1 : 0)
                .allowsHitTesting(cardsVisible)
                .accessibilityHidden(!cardsVisible)
                // only the fade-out is animated, with its own curve whatever animation the update carries (the call
                // sites animate on focus); the return to full opacity is not
                .animation(cardsVisible ? nil : .easeOut(duration: cardsFadeOutDuration), value: cardsVisible)
            }
        }
        // with the block, its last card ends 16 above the container, whose button starts 8 lower: 24 to the button
        .padding(.bottom, cardsInLayout ? .margin16 : .margin32)
        .frame(minHeight: keyboardShown ? 0 : (restingHeight ?? 0), alignment: .top)
        // the keyboard covers the block whenever `keyboardShown` changes, so an update that changes it carries no
        // animation into this view: the block, the padding and the min height switch in one step
        .transaction(value: keyboardShown) { transaction in
            transaction.animation = nil
        }
        // the first measured resting height is applied in one step, whatever animation its update carries (a Swap tab
        // switch clears focus, animated, in the update that can bring it), so the block never slides from the top
        .transaction(value: restingHeight == nil) { transaction in
            transaction.animation = nil
        }
        // the block turns visible again (`.covering` to `.absent`) already in its place: an update that brings it back
        // carries no animation into this view. Only that direction: the one into `.covering` comes with the focus
        // change at will-show, whose animation the content keeps, and the block's fade-out sets its own
        .transaction(value: cardsVisible) { transaction in
            if cardsVisible {
                transaction.animation = nil
            }
        }
    }
}
