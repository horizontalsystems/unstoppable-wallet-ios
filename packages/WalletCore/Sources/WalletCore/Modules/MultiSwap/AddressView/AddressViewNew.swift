import MarketKit
import SwiftUI

struct AddressViewNew: View {
    /// How the input's height follows an address set from outside (paste, scan, a picked row, clearing). A screen
    /// moving its own content with the input uses the same animation
    static let resizeAnimation: Animation = .easeOut(duration: 0.2)
    /// The longest an outside text waits for its parse result before it is applied anyway (a name lookup)
    private static let parseWait: TimeInterval = 0.3

    private let maxLineLimit = 6
    private let placeholder = "send.address_or_domain_placeholder".localized

    @StateObject var viewModel: AddressViewModelNew

    @Binding var text: String
    @Binding var result: AddressInput.Result
    @Binding var foregroundColor: Color
    private let isInvalid: Bool
    private let errorDescription: String?
    private let errorIdentifier: String?
    private let identifier: String?
    private let buttonIdentifiers: ButtonIdentifiers?
    private let onShortcut: (() -> Void)?

    @State private var fieldText = ""

    init(initial: AddressInput.Initial, text: Binding<String>, result: Binding<AddressInput.Result>, parserFilter: AddressParserFactory.ParserFilter?, isInvalid: Bool, errorDescription: String? = nil, errorIdentifier: String? = nil, foregroundColor: Binding<Color> = .constant(.themeLeah), identifier: String? = nil, buttonIdentifiers: ButtonIdentifiers? = nil, onShortcut: (() -> Void)? = nil) {
        _viewModel = StateObject(wrappedValue: AddressViewModelNew(initial: initial, parserFilter: parserFilter))

        _text = text
        _result = result
        _foregroundColor = foregroundColor
        self.isInvalid = isInvalid
        self.errorDescription = errorDescription
        self.errorIdentifier = errorIdentifier
        self.identifier = identifier
        self.buttonIdentifiers = buttonIdentifiers
        self.onShortcut = onShortcut
    }

    var body: some View {
        ThemeInput(
            kind: .field,
            state: isInvalid ? .error : .normal,
            description: isInvalid ? errorDescription : nil,
            descriptionIdentifier: errorIdentifier,
            buttons: buttons
        ) {
            textField(
                placeholder: placeholder,
                text: $fieldText
            )
            .onAppear {
                viewModel.text = text
                fieldText = text
            }
            .onChange(of: fieldText) { _, fieldText in
                if viewModel.text != fieldText {
                    viewModel.text = fieldText
                }
            }
            .onChange(of: text) { _, newText in
                if newText != viewModel.text {
                    viewModel.text = newText
                }
            }
            .onChange(of: viewModel.text) { _, newText in
                if newText != text {
                    text = newText
                }

                scheduleFieldTextApply()
            }
            .onChange(of: viewModel.result) { _, newResult in
                if newResult != result {
                    result = newResult
                }

                // the result is known: an outside text held back for it goes in now
                if !newResult.isLoading {
                    scheduleFieldTextApply()
                }
            }
            .font(.themeBody)
            .foregroundStyle(foregroundColor)
            .tint(.themeInputFieldTintColor)
            .autocorrectionDisabled()
            .autocapitalization(.none)
            // the text and the placeholder take their new place at once: only the input's frame and the views
            // around it follow the animation of an outside text change
            .transaction { $0.animation = nil }
        }
    }

    /// Applies an outside text (paste, scan, a picked row, clearing) to the field. Typed text never needs it: the
    /// field already holds it.
    ///
    /// - After the buttons have been laid out: a vertical TextField keeps a stale height if its text and width change
    ///   in the same layout pass (iOS 27).
    /// - After the parse result: the result may replace what the screen shows below the input, and a view inserted
    ///   while the input grows lands at its final place. Shown first, it moves with the input. A lookup that takes
    ///   longer than `parseWait` does not hold the text back.
    /// - With an animation, so the input growing to more lines and what sits below it move instead of jumping; the
    ///   field's own content opts out.
    ///
    /// Each scheduled apply is for one text over one field content: it does nothing once either has moved on (a
    /// newer text, a typed character), so a late block can neither undo typing nor apply a newer text early.
    private func scheduleFieldTextApply() {
        guard fieldText != viewModel.text else {
            return
        }

        let target = viewModel.text
        let shown = fieldText
        let apply = { applyFieldText(target: target, ifFieldStill: shown) }

        if viewModel.result.isLoading {
            DispatchQueue.main.asyncAfter(deadline: .now() + Self.parseWait, execute: apply)
        } else {
            DispatchQueue.main.async(execute: apply)
        }
    }

    private func applyFieldText(target: String, ifFieldStill shown: String) {
        guard viewModel.text == target, fieldText == shown, fieldText != target else {
            return
        }

        withAnimation(Self.resizeAnimation) {
            fieldText = target
        }
    }

    private var buttons: [ThemeInputButton] {
        guard viewModel.text.isEmpty else {
            return [.delete(identifier: buttonIdentifiers?.clear) { viewModel.onTapDelete() }]
        }

        return viewModel.shortcuts.enumerated().map { index, shortcut in
            switch shortcut {
            case let .icon(name):
                return .icon(name, identifier: buttonIdentifiers?.identifier(icon: name)) {
                    onShortcut?()
                    viewModel.onTap(index: index)
                }
            case let .text(title):
                return .text(title, style: .primary, identifier: buttonIdentifiers?.paste) {
                    onShortcut?()
                    viewModel.onTap(index: index)
                }
            }
        }
    }

    @ViewBuilder func textField(placeholder: String, text: Binding<String>) -> some View {
        let field = baseTextField(placeholder: placeholder, text: text)

        if let identifier {
            field.accessibilityIdentifier(identifier)
        } else {
            field
        }
    }

    private func baseTextField(placeholder: String, text: Binding<String>) -> some View {
        TextField(
            placeholder,
            text: text,
            prompt: Text(placeholder).foregroundColor(.themeAndy),
            axis: .vertical
        )
        .lineLimit(1 ... maxLineLimit)
    }
}

extension AddressViewNew {
    struct ButtonIdentifiers {
        let scan: String?
        let paste: String?
        let clear: String?

        /// the icon names come from AddressViewModelNew.shortcuts
        func identifier(icon: String) -> String? {
            switch icon {
            case "scan": return scan
            default: return nil
            }
        }
    }
}
