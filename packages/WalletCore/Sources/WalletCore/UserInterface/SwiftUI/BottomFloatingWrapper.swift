import Combine
import SwiftUI
import UIKit

/// Places `bottomContent` over the bottom of `content` on a transparent container: no background, no gradient.
/// The scroll content passes under it and still scrolls fully above it, and the container follows the keyboard.
/// `content` reads the height of the area above the container with the keyboard down in `\.bottomFloatingRestingHeight`;
/// the value does not change while the keyboard is shown, hidden or moving.
struct BottomFloatingWrapper<Content: View, BottomContent: View>: View {
    private let content: Content
    private let bottomContent: BottomContent

    @ObservedObject private var keyboard = KeyboardPresence.shared

    /// The wrapper's own size and the bottom container's height, as laid out now (keyboard included)
    @State private var size: CGSize?
    @State private var bottomHeight: CGFloat?
    /// The resting height taken from a layout made with no keyboard on screen, kept while the keyboard is present
    @State private var latched: Latched?

    init(@ViewBuilder content: () -> Content, @ViewBuilder bottomContent: () -> BottomContent) {
        self.content = content()
        self.bottomContent = bottomContent()
    }

    /// Without a keyboard, the live layout is the resting one. From the keyboard's will-show to its did-hide the value is
    /// frozen at the last keyboard-free layout of the same width, so neither the keyboard's frame nor its animation reaches it.
    /// With no such layout (a screen opened with the keyboard already coming up), the keyboard's part of the shrink is added
    /// back: its height above the window's own bottom inset, both read from UIKit, which the keyboard does not change.
    private var restingHeight: CGFloat? {
        guard let size, let bottomHeight else {
            return nil
        }

        guard keyboard.isPresent else {
            return max(size.height - bottomHeight, 0)
        }

        if let latched, latched.width == size.width {
            return latched.height
        }

        let containerInset = UIWindow.keyWindow?.safeAreaInsets.bottom ?? 0
        return max(size.height + max(keyboard.height - containerInset, 0) - bottomHeight, 0)
    }

    var body: some View {
        content
            .environment(\.bottomFloatingRestingHeight, restingHeight)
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
            // the wrapper's frame comes from its parent only (its content is a ScrollView), so the content's size cannot change it
            .onGeometryChange(for: CGSize.self) { proxy in
                proxy.size
            } action: { newSize in
                size = newSize
                scheduleLatch()
            }
            .onChange(of: keyboard.isPresent) { _, isPresent in
                if !isPresent {
                    latchIfKeyboardAbsent()
                }
            }
    }

    /// Decided one main-queue turn later: a layout that the keyboard's own notification caused may be reported before
    /// `keyboard` has seen that notification, and by the next turn it has
    private func scheduleLatch() {
        DispatchQueue.main.async {
            latchIfKeyboardAbsent()
        }
    }

    private func latchIfKeyboardAbsent() {
        guard !keyboard.isPresent, let size, let bottomHeight else {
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

/// The software keyboard as UIKit announces it: present from will-show to did-hide (its whole show and hide animations
/// included), and the height it covers on screen at the end of its current move
private final class KeyboardPresence: ObservableObject {
    static let shared = KeyboardPresence()

    @Published private(set) var isPresent = false
    @Published private(set) var height: CGFloat = 0

    private var cancellables = Set<AnyCancellable>()

    private init() {
        let center = NotificationCenter.default

        center.publisher(for: UIResponder.keyboardWillShowNotification)
            .sink { [weak self] _ in self?.set(isPresent: true) }
            .store(in: &cancellables)

        center.publisher(for: UIResponder.keyboardDidHideNotification)
            .sink { [weak self] _ in self?.set(isPresent: false) }
            .store(in: &cancellables)

        center.publisher(for: UIResponder.keyboardWillChangeFrameNotification)
            .sink { [weak self] notification in self?.update(notification: notification) }
            .store(in: &cancellables)
    }

    private func set(isPresent: Bool) {
        if self.isPresent != isPresent {
            self.isPresent = isPresent
        }
    }

    private func update(notification: Notification) {
        guard let frame = notification.userInfo?[UIResponder.keyboardFrameEndUserInfoKey] as? CGRect else {
            return
        }

        let screenBounds = (notification.object as? UIScreen)?.bounds ?? UIScreen.main.bounds
        let height = frame.intersection(screenBounds).height

        if self.height != height {
            self.height = height
        }
    }
}

private struct BottomFloatingRestingHeightKey: EnvironmentKey {
    static let defaultValue: CGFloat? = nil
}

extension EnvironmentValues {
    /// The height of the content area above a `BottomFloatingWrapper`'s bottom container with the keyboard down;
    /// `nil` outside the wrapper or before its first measurement
    var bottomFloatingRestingHeight: CGFloat? {
        get { self[BottomFloatingRestingHeightKey.self] }
        set { self[BottomFloatingRestingHeightKey.self] = newValue }
    }
}
