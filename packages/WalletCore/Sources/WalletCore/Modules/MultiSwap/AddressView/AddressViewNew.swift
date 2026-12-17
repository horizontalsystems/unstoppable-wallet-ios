import MarketKit
import SwiftUI

struct AddressViewNew: View {
    /// The one animation of the Enter Address input's changes and what follows them: its border, its check status (a
    /// cross-fade), its buttons, its height as the text takes more or fewer lines, the error caption under it and the
    /// tabs that move with it, and the `Next` button
    static let resizeAnimation: Animation = .easeOut(duration: 0.2)
    /// The longest an outside text waits for its parse result before it is applied anyway (a name lookup)
    private static let parseWait: TimeInterval = 0.3
    /// The lines of text the `.area` input keeps at least, empty included
    private static let areaMinLineCount = 2

    private let placeholder = "send.address_or_domain_placeholder".localized

    @StateObject var viewModel: AddressViewModelNew

    @Binding var text: String
    @Binding var result: AddressInput.Result
    private let isInvalid: Bool
    /// `true`: a single-line field, which shows the value on one line cut in the middle while it is not focused.
    /// `false`: a field that grows to as many lines as the value takes, so the whole value shows, focused or not
    private let truncatesWhenUnfocused: Bool
    /// `.area`: the buttons sit on their own row under the text, with the check status at its leading end
    private let inputKind: ThemeInputKind
    private let checkStatus: AddressCheckStatus?
    /// The error caption's place under the input is kept also without an error, so a one-line error moves nothing below
    private let reservesErrorLine: Bool
    private let errorDescription: String?
    private let errorIdentifier: String?
    private let identifier: String?
    private let buttonIdentifiers: ButtonIdentifiers?
    private let onShortcut: (() -> Void)?
    /// The caller's focus, when it moves focus itself; otherwise the view keeps its own
    private let externalFocus: FocusState<Bool>.Binding?

    @State private var fieldText = ""
    @FocusState private var ownFocus: Bool
    /// Keeps UIKit from animating the focused field's text to its end. Acts only while `truncatesWhenUnfocused` is
    /// true: the multi-line field has no anchor for it
    @State private var endScroller = TextFieldEndScroller()

    init(initial: AddressInput.Initial, text: Binding<String>, result: Binding<AddressInput.Result>, parserFilter: AddressParserFactory.ParserFilter?, isSwapRecipient: Bool = false, isInvalid: Bool, truncatesWhenUnfocused: Bool = true, inputKind: ThemeInputKind = .field, checkStatus: AddressCheckStatus? = nil, reservesErrorLine: Bool = false, errorDescription: String? = nil, errorIdentifier: String? = nil, identifier: String? = nil, buttonIdentifiers: ButtonIdentifiers? = nil, isFocused: FocusState<Bool>.Binding? = nil, onShortcut: (() -> Void)? = nil) {
        _viewModel = StateObject(wrappedValue: AddressViewModelNew(initial: initial, parserFilter: parserFilter, isSwapRecipient: isSwapRecipient))

        _text = text
        _result = result
        self.isInvalid = isInvalid
        self.truncatesWhenUnfocused = truncatesWhenUnfocused
        self.inputKind = inputKind
        self.checkStatus = checkStatus
        self.reservesErrorLine = reservesErrorLine
        self.errorDescription = errorDescription
        self.errorIdentifier = errorIdentifier
        self.identifier = identifier
        self.buttonIdentifiers = buttonIdentifiers
        externalFocus = isFocused
        self.onShortcut = onShortcut
    }

    private var focus: FocusState<Bool>.Binding {
        externalFocus ?? $ownFocus
    }

    /// The multi-line field shows the whole value itself
    private var showsUnfocusedValue: Bool {
        truncatesWhenUnfocused && !focus.wrappedValue && !fieldText.isEmpty
    }

    var body: some View {
        ThemeInput(
            kind: inputKind,
            state: isInvalid ? .error : (checkStatus?.inputState ?? .normal),
            description: isInvalid ? errorDescription : nil,
            descriptionIdentifier: errorIdentifier,
            status: checkStatus?.inputStatus,
            reservesDescriptionLine: reservesErrorLine,
            buttons: buttons
        ) {
            // on one baseline: the value and the field's text sit at the same height
            ZStack(alignment: Alignment(horizontal: .leading, vertical: .firstTextBaseline)) {
                textField(
                    placeholder: placeholder,
                    text: $fieldText
                )
                .focused(focus)
                .background {
                    if truncatesWhenUnfocused {
                        TextFieldEndScroller.Anchor(scroller: endScroller)
                    }
                }
                // hidden, not removed: the input keeps the field's height and the field its focus handling. The shown
                // value stands for it, also to accessibility
                .opacity(showsUnfocusedValue ? 0 : 1)
                .accessibilityHidden(showsUnfocusedValue)

                if showsUnfocusedValue {
                    unfocusedValue
                }
            }
            .onThemeInputFocusRequest {
                focus.wrappedValue = true
            }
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
            .foregroundStyle(ColorStyle.primary.color)
            .tint(.themeInputFieldTintColor)
            .autocorrectionDisabled()
            .autocapitalization(.none)
            // the field's text, its placeholder and the swap between the field and the unfocused value never animate,
            // neither with the views around the input (the error caption) nor with a caller's transaction
            .transaction { $0.animation = nil }
        }
        // the `.area` input (Enter Address): its buttons swap (scan and paste, or delete) with a fade. The `.field`
        // input gets no animation of its own here, as its field's width follows the buttons
        .modifier(ButtonSwapAnimation(isActive: animatesChanges, isEmpty: viewModel.text.isEmpty))
    }

    /// The `.area` input that shows the whole value animates its changes: its height as the value takes more or fewer
    /// lines, and its buttons. The text itself never animates
    private var animatesChanges: Bool {
        inputKind == .area && !truncatesWhenUnfocused
    }

    /// Applies an outside text (paste, scan, a picked row, clearing) to the field. Typed text never needs it: the
    /// field already holds it.
    ///
    /// - After the buttons have been laid out: the field's width follows the buttons that the new text brings, and the
    ///   multi-line field keeps a stale height if its text and width change in the same layout pass (iOS 27).
    /// - After the parse result: the result may replace what the screen shows below the input, so the text and what
    ///   follows from it appear together. A lookup that takes longer than `parseWait` does not hold the text back.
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

        // an outside text (paste, scan, a picked row, clearing) may take another number of lines: the input and what
        // sits below it resize smoothly
        if animatesChanges {
            withAnimation(Self.resizeAnimation) {
                fieldText = target
            }
        } else {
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

    @ViewBuilder private var unfocusedValue: some View {
        let text = ThemeText(fieldText, style: .body, colorStyle: .primary)
            .lineLimit(1)

        // A value that fits starts where the field's text starts. A value cut in the middle ends at the trailing edge,
        // where the focused field shows the end of the text: the end stays in place when focus comes or goes
        let view = ViewThatFits(in: .horizontal) {
            text.fixedSize(horizontal: true, vertical: false)

            text
                .truncationMode(.middle)
                .frame(maxWidth: .infinity, alignment: .trailing)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .contentShape(Rectangle())
        // the hidden field takes no touches, so the shown value hands them on to it
        .onTapGesture {
            focus.wrappedValue = true
        }

        if let identifier {
            view.accessibilityIdentifier(TestTags.inputValue(identifier))
        } else {
            view
        }
    }

    @ViewBuilder private func textField(placeholder: String, text: Binding<String>) -> some View {
        let field = baseTextField(placeholder: placeholder, text: text)

        if let identifier {
            field.accessibilityIdentifier(identifier)
        } else {
            field
        }
    }

    @ViewBuilder private func baseTextField(placeholder: String, text: Binding<String>) -> some View {
        let prompt = Text(placeholder).foregroundColor(.themeAndy)

        if truncatesWhenUnfocused {
            TextField(placeholder, text: text, prompt: prompt)
        } else if inputKind == .area {
            // the empty input keeps the height of two lines of text. A typed character that wraps the text to another
            // line resizes the input smoothly; the field's own text is kept out of the animation above
            TextField(placeholder, text: text.animation(Self.resizeAnimation), prompt: prompt, axis: .vertical)
                .lineLimit(Self.areaMinLineCount...)
        } else {
            TextField(placeholder, text: text, prompt: prompt, axis: .vertical)
        }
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

/// Animates a change of `isEmpty` only while `isActive`; otherwise adds nothing, so an animation the caller runs still
/// reaches the input
private struct ButtonSwapAnimation: ViewModifier {
    let isActive: Bool
    let isEmpty: Bool

    func body(content: Content) -> some View {
        if isActive {
            content.animation(AddressViewNew.resizeAnimation, value: isEmpty)
        } else {
            content
        }
    }
}
