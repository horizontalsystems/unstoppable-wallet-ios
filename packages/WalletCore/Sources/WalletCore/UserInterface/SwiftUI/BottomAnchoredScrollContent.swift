import SwiftUI

/// The content of a vertical ScrollView inside a BottomFloatingWrapper. Its `cards` block sits at the bottom of
/// the area above the bottom container (keyboard down) while everything fits, and follows `content` in normal
/// scroll flow once it does not. The keyboard does not move it.
/// `hasCards` tells whether the block is drawn, since an empty builder cannot be detected.
struct BottomAnchoredScrollContent<Content: View, Cards: View>: View {
    private let hasCards: Bool
    private let content: Content
    private let cards: Cards

    @Environment(\.bottomFloatingRestingHeight) private var restingHeight

    init(hasCards: Bool, @ViewBuilder content: () -> Content, @ViewBuilder cards: () -> Cards) {
        self.hasCards = hasCards
        self.content = content()
        self.cards = cards()
    }

    var body: some View {
        VStack(spacing: 0) {
            content

            Spacer(minLength: 0)

            if hasCards {
                VStack(spacing: .margin12) {
                    cards
                }
                .padding(.top, .margin16)
                .padding(.horizontal, .margin16)
            }
        }
        // with the block, its last card ends 16 above the container, whose button starts 8 lower: 24 to the button
        .padding(.bottom, hasCards ? .margin16 : .margin32)
        .frame(minHeight: restingHeight ?? 0, alignment: .top)
    }
}
