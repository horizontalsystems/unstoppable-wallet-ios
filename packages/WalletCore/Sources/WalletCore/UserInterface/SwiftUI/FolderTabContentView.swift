import SwiftUI
import UIKit

/// Content under a `FolderTabHeaderView`. When the current item changes, the outgoing content fades out quickly while
/// sliding away, and the incoming content slides in from the side of the switch and fades in after a short delay. Each
/// property runs on its own explicit animation, so a switch during the animation continues from the current state.
/// A switch ends text editing, so the keyboard starts closing with its own animation at the switch, unless the screen
/// opts out because its text field sits outside the content (a navigation bar search field filtering the content).
struct FolderTabContentView<Item: Hashable, Content: View>: View {
    private let items: [Item]
    private let currentItem: Item
    private let endsEditingOnSwitch: Bool
    private let content: (Item) -> Content

    @State private var displayedItem: Item
    @State private var outgoingItem: Item?
    @State private var direction: CGFloat = 1
    @State private var hasSwitched = false
    @State private var switchCount = 0

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    init(items: [Item], currentItem: Item, endsEditingOnSwitch: Bool = true, @ViewBuilder content: @escaping (Item) -> Content) {
        self.items = items
        self.currentItem = currentItem
        self.endsEditingOnSwitch = endsEditingOnSwitch
        self.content = content
        _displayedItem = State(initialValue: currentItem)
    }

    var body: some View {
        ZStack(alignment: .top) {
            ForEach(layerItems, id: \.self) { item in
                FolderTabContentLayer(
                    isCurrent: item == displayedItem,
                    direction: direction,
                    animatesAppearance: hasSwitched,
                    reduceMotion: reduceMotion
                ) {
                    content(item)
                }
            }
        }
        .onChange(of: currentItem) { _, newItem in
            guard newItem != displayedItem else {
                return
            }

            let oldIndex = items.firstIndex(of: displayedItem) ?? 0
            let newIndex = items.firstIndex(of: newItem) ?? 0

            // layers are inserted, removed and re-roled without any transaction animation: every visible change is
            // driven by the layers' own explicit animations
            var transaction = Transaction(animation: nil)
            transaction.disablesAnimations = true

            withTransaction(transaction) {
                direction = newIndex >= oldIndex ? 1 : -1
                hasSwitched = true
                outgoingItem = displayedItem
                displayedItem = newItem
                switchCount += 1
            }

            // the outgoing content stays on screen for the transition: a field in it would otherwise keep the keyboard
            // up until the layer is removed, and the keyboard would then vanish without its animation.
            // The resign is deferred one run-loop turn to keep the keyboard's safe-area relayout out of the tab-switch
            // update, which would otherwise make the header's tab titles jump
            if endsEditingOnSwitch {
                DispatchQueue.main.async {
                    UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil)
                }
            }
        }
        .task(id: switchCount) {
            guard switchCount > 0 else {
                return
            }

            let scheduledSwitch = switchCount

            try? await Task.sleep(for: .seconds(FolderTabTransition.duration))

            // a later switch cancels this task and schedules its own removal; the check also covers a cancellation
            // that arrives after the sleep has finished
            guard !Task.isCancelled, scheduledSwitch == switchCount else {
                return
            }

            var transaction = Transaction(animation: nil)
            transaction.disablesAnimations = true

            withTransaction(transaction) {
                outgoingItem = nil
            }
        }
    }

    /// The displayed item and, during a switch, the outgoing one, in the order of `items`.
    private var layerItems: [Item] {
        guard let outgoingItem, outgoingItem != displayedItem else {
            return [displayedItem]
        }

        let outgoingIndex = items.firstIndex(of: outgoingItem) ?? 0
        let displayedIndex = items.firstIndex(of: displayedItem) ?? 0

        return outgoingIndex < displayedIndex ? [outgoingItem, displayedItem] : [displayedItem, outgoingItem]
    }
}

private struct FolderTabContentLayer<Content: View>: View {
    private let isCurrent: Bool
    private let direction: CGFloat
    private let reduceMotion: Bool
    private let content: Content

    @State private var opacity: Double
    @State private var offsetX: CGFloat

    init(isCurrent: Bool, direction: CGFloat, animatesAppearance: Bool, reduceMotion: Bool, @ViewBuilder content: () -> Content) {
        self.isCurrent = isCurrent
        self.direction = direction
        self.reduceMotion = reduceMotion
        self.content = content()

        _opacity = State(initialValue: animatesAppearance ? 0 : 1)
        _offsetX = State(initialValue: animatesAppearance && !reduceMotion ? FolderTabTransition.slideDistance * direction : 0)
    }

    var body: some View {
        content
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
            // the layer resolves its geometry as one unit: content inserted while the container resizes with the
            // closing keyboard is laid out relative to the layer instead of animating up from its initial frame, and
            // the horizontal offset moves the layer as a whole
            .geometryGroup()
            .offset(x: offsetX)
            .opacity(opacity)
            .allowsHitTesting(isCurrent)
            .accessibilityHidden(!isCurrent)
            .onAppear {
                if isCurrent {
                    animateIn()
                }
            }
            .onChange(of: isCurrent) { _, isCurrent in
                if isCurrent {
                    animateIn()
                } else {
                    animateOut()
                }
            }
    }

    private func animateIn() {
        withAnimation(FolderTabTransition.slideAnimation) {
            offsetX = 0
        }

        withAnimation(FolderTabTransition.insertionFade) {
            opacity = 1
        }
    }

    private func animateOut() {
        withAnimation(FolderTabTransition.slideAnimation) {
            offsetX = reduceMotion ? 0 : -FolderTabTransition.slideDistance * direction
        }

        withAnimation(FolderTabTransition.removalFade) {
            opacity = 0
        }
    }
}

private enum FolderTabTransition {
    static let slideDistance: CGFloat = 30
    static let duration: Double = 0.3
    static let slideAnimation = Animation.timingCurve(0.4, 0, 0.2, 1, duration: duration)
    static let insertionFade = Animation.timingCurve(0, 0, 0.2, 1, duration: 0.21).delay(0.09)
    static let removalFade = Animation.timingCurve(0.4, 0, 1, 1, duration: 0.09)
}
