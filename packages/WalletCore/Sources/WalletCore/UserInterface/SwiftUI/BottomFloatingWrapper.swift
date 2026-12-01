import SwiftUI

/// Places `bottomContent` over the bottom of `content` on a transparent container: no background, no gradient.
/// The scroll content passes under it and still scrolls fully above it, and the container follows the keyboard.
struct BottomFloatingWrapper<Content: View, BottomContent: View>: View {
    private let content: Content
    private let bottomContent: BottomContent

    init(@ViewBuilder content: () -> Content, @ViewBuilder bottomContent: () -> BottomContent) {
        self.content = content()
        self.bottomContent = bottomContent()
    }

    var body: some View {
        content
            .safeAreaInset(edge: .bottom, spacing: 0) {
                bottomContent
                    .padding(EdgeInsets(top: .margin8, leading: .margin24, bottom: .margin16, trailing: .margin24))
                    .background {
                        // draws nothing, but a tap that misses the button stops here instead of reaching the content below;
                        // it reaches down through the home-indicator strip, not under the keyboard, and does not move the button
                        Color.clear
                            .contentShape(Rectangle())
                            .onTapGesture {}
                            .ignoresSafeArea(.container, edges: .bottom)
                    }
            }
    }
}
