import Combine
import SwiftUI
import UIKit

/// Places `bottomContent` over the bottom of `content` on a transparent container: no background, no gradient.
/// The scroll content passes under it and still scrolls fully above it, and the container follows the keyboard.
/// `content` reads the height of the area above the container with the keyboard down in `\.bottomFloatingRestingHeight`;
/// the value does not change while the keyboard is shown, hidden or moving. It also reads in `\.bottomFloatingKeyboard`
/// whether the software keyboard takes space in the wrapper's layout, and whether it has finished showing.
struct BottomFloatingWrapper<Content: View, BottomContent: View>: View {
    private let content: Content
    private let bottomContent: BottomContent

    @ObservedObject private var keyboard = KeyboardPresence.shared
    @Environment(\.displayScale) private var displayScale

    /// The wrapper's own size and the bottom container's height, as laid out now (keyboard included)
    @State private var size: CGSize?
    @State private var bottomHeight: CGFloat?
    /// The wrapper's height as laid out with the keyboard's safe-area inset ignored: its height with the keyboard down
    @State private var keyboardFreeHeight: CGFloat?
    /// The resting height taken from a layout made with no keyboard on screen, kept while the keyboard is present or
    /// still takes space in the layout
    @State private var latched: Latched?
    /// Published to `content` as `\.bottomFloatingKeyboard == .shown`. Turns `true` once the keyboard's show animation has
    /// ended (its did-show, or a later layout while no new show is under way) if the layout gives the keyboard space;
    /// turns `false` only when the layout no longer gives the keyboard any space. Keyboard hide notifications alone never
    /// clear it, since UIKit can post them while the keyboard stays on screen.
    @State private var keyboardShown = false

    init(@ViewBuilder content: () -> Content, @ViewBuilder bottomContent: () -> BottomContent) {
        self.content = content()
        self.bottomContent = bottomContent()
    }

    /// Without a keyboard, the live layout is the resting one. From the keyboard's will-show to its did-hide, and for as long
    /// as the layout still gives the keyboard space, the value is frozen at the last keyboard-free layout of the same width,
    /// so neither the keyboard's frame nor its animation reaches it.
    /// With no such layout (a screen opened with the keyboard already coming up, or a tab whose wrapper first appears
    /// under the keyboard), it is the wrapper's keyboard-free height less the bottom container: the same layout measured
    /// with the keyboard's inset ignored, so it does not change while the keyboard moves either, and equals what the latch
    /// records once the keyboard is down. The keyboard's frame from its notifications is not used, since it changes at the
    /// start of a move, before the layout follows.
    private var restingHeight: CGFloat? {
        guard let size, let bottomHeight else {
            return nil
        }

        guard keyboard.isPresent || keyboardOverlap > 0 else {
            return max(size.height - bottomHeight, 0)
        }

        if let latched, latched.width == size.width {
            return latched.height
        }

        guard let keyboardFreeHeight else {
            return nil
        }

        return max(keyboardFreeHeight - bottomHeight, 0)
    }

    /// How much of the wrapper the keyboard's safe-area inset takes in the current layout; 0 with the keyboard down.
    /// A difference of up to one and a half device pixels is a rounding leftover (one pixel, plus floating-point error),
    /// not a keyboard, and counts as 0 in every check; any real keyboard takes tens of points.
    private var keyboardOverlap: CGFloat {
        guard let size, let keyboardFreeHeight else {
            return 0
        }

        let overlap = keyboardFreeHeight - size.height
        let pixel = displayScale > 0 ? 1 / displayScale : 1

        return overlap <= pixel * 1.5 ? 0 : overlap
    }

    /// Taken from the layout, which gives the keyboard space in the pass that starts its show and takes it back in the
    /// pass that starts a real dismissal; `.shown` also needs the show to have ended (`keyboardShown`).
    /// Before the wrapper's first measured layout (a tab whose wrapper appears under the keyboard) UIKit's word stands in,
    /// so the cards start out invisible rather than drawn and then faded out
    private var keyboardState: BottomFloatingKeyboard {
        if keyboardShown {
            return .shown
        }

        guard size != nil, keyboardFreeHeight != nil else {
            return keyboard.isPresent ? .covering : .absent
        }

        return keyboardOverlap > 0 ? .covering : .absent
    }

    var body: some View {
        content
            .environment(\.bottomFloatingRestingHeight, restingHeight)
            .environment(\.bottomFloatingKeyboard, keyboardState)
            .safeAreaInset(edge: .bottom, spacing: 0) {
                bottomContent
                    .padding(EdgeInsets(top: .margin8, leading: .margin24, bottom: .margin16, trailing: .margin24))
                    .onGeometryChange(for: CGFloat.self) { proxy in
                        proxy.size.height
                    } action: { height in
                        bottomHeight = height
                        scheduleLatch()
                    }
                    .background {
                        // draws nothing, but a tap that misses the button stops here instead of reaching the content below;
                        // it reaches down through the home-indicator strip, not under the keyboard, and does not move the button
                        Color.clear
                            .contentShape(Rectangle())
                            .onTapGesture {}
                            .ignoresSafeArea(.container, edges: .bottom)
                    }
            }
            .background {
                // draws nothing; spans the wrapper plus the part of the keyboard's inset below it
                Color.clear
                    .onGeometryChange(for: CGFloat.self) { proxy in
                        proxy.size.height
                    } action: { height in
                        keyboardFreeHeight = height
                        handleKeyboardFreeHeightChange()
                    }
                    .ignoresSafeArea(.keyboard, edges: .bottom)
            }
            // the wrapper's frame comes from its parent only (its content is a ScrollView), so the content's size cannot change it
            .onGeometryChange(for: CGSize.self) { proxy in
                proxy.size
            } action: { newSize in
                size = newSize
                handleSizeChange()
            }
            .onChange(of: keyboard.isPresent) { _, isPresent in
                if !isPresent {
                    latchIfKeyboardAbsent()
                }
            }
            .onChange(of: keyboard.showFinished) { _, showFinished in
                if showFinished {
                    markKeyboardShownIfSettled()
                }
            }
    }

    /// A real dismissal changes only the wrapper's size (the keyboard-free height is measured with the keyboard's inset
    /// ignored), so a size that leaves the keyboard no space means the keyboard is really leaving (or gone): `content`
    /// gets its keyboard-down layout back at once, while the keyboard still covers the bottom and before it slides down
    private func handleSizeChange() {
        scheduleLatch()

        if keyboardOverlap == 0 {
            clearKeyboardShown()
        } else {
            scheduleMarkKeyboardShown()
        }
    }

    /// A new keyboard-free height alone does not mean the keyboard is leaving: when the wrapper's frame shrinks, this
    /// measurement can arrive before the new size of the same pass, and the new keyboard-free height against the old size
    /// shows no keyboard space for a moment. So a zero overlap is checked again a main-queue turn later, by when both
    /// measurements of the pass are stored
    private func handleKeyboardFreeHeightChange() {
        scheduleLatch()

        if keyboardOverlap == 0 {
            DispatchQueue.main.async {
                if keyboardOverlap == 0 {
                    clearKeyboardShown()
                }
            }
        } else {
            scheduleMarkKeyboardShown()
        }
    }

    private func clearKeyboardShown() {
        if keyboardShown {
            keyboardShown = false
        }
    }

    /// The layout gave the keyboard space again with no will-show (an inset that dropped and came back), or the wrapper
    /// appeared under a keyboard that had already finished showing; decided a turn later, by when a will-show behind this
    /// layout has reset `showFinished`
    private func scheduleMarkKeyboardShown() {
        DispatchQueue.main.async {
            markKeyboardShownIfSettled()
        }
    }

    private func markKeyboardShownIfSettled() {
        if keyboard.showFinished, keyboardOverlap > 0, !keyboardShown {
            keyboardShown = true
        }
    }

    /// Decided one main-queue turn later: a layout that the keyboard's own notification caused may be reported before
    /// `keyboard` has seen that notification, and by the next turn it has
    private func scheduleLatch() {
        DispatchQueue.main.async {
            latchIfKeyboardAbsent()
        }
    }

    /// Needs both UIKit's word (its did-hide has arrived, so `isPresent` is `false`) and the layout's (no keyboard inset),
    /// so a did-hide posted while the keyboard stays on screen cannot latch the shrunk layout
    private func latchIfKeyboardAbsent() {
        guard !keyboard.isPresent, keyboardOverlap == 0, let size, let bottomHeight else {
            return
        }

        let new = Latched(width: size.width, height: max(size.height - bottomHeight, 0))

        if latched != new {
            latched = new
        }
    }
}

private extension BottomFloatingWrapper {
    struct Latched: Equatable {
        let width: CGFloat
        let height: CGFloat
    }
}

/// The software keyboard as UIKit announces it. The notifications are not ground truth on their own: UIKit can post hide
/// notifications while the keyboard stays on screen, so the wrapper checks them against its layout.
private final class KeyboardPresence: ObservableObject {
    static let shared = KeyboardPresence()

    /// From will-show to did-hide, the whole show and hide animations included
    @Published private(set) var isPresent = false
    /// Whether the keyboard's latest show has ended: `true` from its did-show to its next will-show. Hide notifications
    /// leave it as it is
    @Published private(set) var showFinished = false

    private var cancellables = Set<AnyCancellable>()

    private init() {
        let center = NotificationCenter.default

        center.publisher(for: UIResponder.keyboardWillShowNotification)
            .sink { [weak self] _ in
                self?.set(isPresent: true)
                self?.set(showFinished: false)
            }
            .store(in: &cancellables)

        center.publisher(for: UIResponder.keyboardDidShowNotification)
            .sink { [weak self] _ in self?.set(showFinished: true) }
            .store(in: &cancellables)

        center.publisher(for: UIResponder.keyboardDidHideNotification)
            .sink { [weak self] _ in self?.set(isPresent: false) }
            .store(in: &cancellables)
    }

    private func set(isPresent: Bool) {
        if self.isPresent != isPresent {
            self.isPresent = isPresent
        }
    }

    private func set(showFinished: Bool) {
        if self.showFinished != showFinished {
            self.showFinished = showFinished
        }
    }
}

private struct BottomFloatingRestingHeightKey: EnvironmentKey {
    static let defaultValue: CGFloat? = nil
}

/// The software keyboard over a `BottomFloatingWrapper`, as the wrapper's layout sees it
enum BottomFloatingKeyboard {
    /// The layout gives the keyboard no space: it is down, or really leaving; also the value outside the wrapper
    case absent
    /// The layout gives the keyboard space, but its show has not ended yet: it is rising, or not yet confirmed as settled
    case covering
    /// The layout gives the keyboard space and its show has ended
    case shown
}

private struct BottomFloatingKeyboardKey: EnvironmentKey {
    static let defaultValue = BottomFloatingKeyboard.absent
}

extension EnvironmentValues {
    /// The height of the content area above a `BottomFloatingWrapper`'s bottom container with the keyboard down;
    /// `nil` outside the wrapper or before its first measurement
    var bottomFloatingRestingHeight: CGFloat? {
        get { self[BottomFloatingRestingHeightKey.self] }
        set { self[BottomFloatingRestingHeightKey.self] = newValue }
    }

    /// Inside a `BottomFloatingWrapper`: `.covering` from the layout pass that starts the software keyboard's show,
    /// `.shown` once the show has ended (its did-show, or a later layout while the keyboard still takes space), and
    /// `.absent` again from the layout pass that starts a real dismissal. Keyboard hide notifications alone never change
    /// it. Before the wrapper's first measured layout it is `.covering` while UIKit reports the keyboard present.
    /// `.absent` outside the wrapper
    var bottomFloatingKeyboard: BottomFloatingKeyboard {
        get { self[BottomFloatingKeyboardKey.self] }
        set { self[BottomFloatingKeyboardKey.self] = newValue }
    }
}
