import SwiftUI

public struct RightChecking: ViewModifier {
    @Binding var state: State

    public init(state: Binding<State>) {
        _state = state
    }

    public func body(content: Content) -> some View {
        HStack(spacing: .margin8) {
            content

            switch state {
            case .idle: EmptyView()
            case .loading: LoaderIcon(size: .iconSize20)
            case .checked:
                ThemeImage("done_e_filled", size: .iconSize20, colorStyle: .green)
            }
        }
    }
}

public extension RightChecking {
    enum State {
        case idle, loading, checked
    }
}
