import Combine
import Foundation

public final class ButtonGroupViewModel: ObservableObject {
    @Published private(set) var buttonStates: [String: ButtonState] = [:]

    func append(id: String, isDisabled: Bool = false) {
        buttonStates[id] = ButtonState(isDisabled: isDisabled)
    }

    func isDisabled(_ buttonId: String) -> Bool {
        buttonStates[buttonId]?.isDisabled ?? false
    }

    func setDisabled(_ isDisabled: Bool, for buttonId: String) {
        buttonStates[buttonId]?.isDisabled = isDisabled
    }

    func removeButton(_ id: String) {
        buttonStates.removeValue(forKey: id)
    }
}

extension ButtonGroupViewModel {
    struct ButtonState {
        var isDisabled: Bool
    }
}

public extension ButtonGroupViewModel {
    struct ButtonGroup: Identifiable {
        public let id: String
        let buttons: [ButtonItem]
        let alignment: Alignment

        public init(
            id: String = UUID().description,
            buttons: [ButtonItem],
            alignment: Alignment = .vertical
        ) {
            self.id = id
            self.buttons = buttons
            self.alignment = alignment
        }

        public enum Alignment {
            case horizontal
            case vertical
        }
    }

    struct ButtonItem: Identifiable {
        public let id: String
        let style: ThemeButton.Style
        let mode: ThemeButton.Mode
        let title: String
        let icon: String?
        let identifier: String?
        let action: () -> Void

        public init(
            id: String = UUID().description,
            style: ThemeButton.Style,
            mode: ThemeButton.Mode = .solid,
            title: String,
            icon: String? = nil,
            identifier: String? = nil,
            action: @escaping () -> Void
        ) {
            self.id = id
            self.style = style
            self.mode = mode
            self.title = title
            self.icon = icon
            self.identifier = identifier
            self.action = action
        }
    }
}
