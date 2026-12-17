import SwiftUI

public struct ThemeInput<Content: View>: View {
    private let kind: ThemeInputKind
    private let state: ThemeInputState
    private let description: String?
    private let descriptionIdentifier: String?
    private let status: ThemeInputStatus?
    private let reservesDescriptionLine: Bool
    private let buttons: [ThemeInputButton]
    private let content: Content

    @State private var focusRequest = 0

    /// `status`: a line at the leading end of the buttons row, shown only for the `.area` kind.
    /// `reservesDescriptionLine`: the description's place keeps one caption line also without a description
    public init(
        kind: ThemeInputKind = .field,
        state: ThemeInputState = .normal,
        description: String? = nil,
        descriptionIdentifier: String? = nil,
        status: ThemeInputStatus? = nil,
        reservesDescriptionLine: Bool = false,
        buttons: [ThemeInputButton] = [],
        @ViewBuilder content: () -> Content
    ) {
        self.kind = kind
        self.state = state
        self.description = description
        self.descriptionIdentifier = descriptionIdentifier
        self.status = status
        self.reservesDescriptionLine = reservesDescriptionLine
        self.buttons = buttons
        self.content = content()
    }

    /// `status`: a line at the leading end of the buttons row, shown only for the `.area` kind.
    /// `reservesDescriptionLine`: the description's place keeps one caption line also without a description
    public init(
        kind: ThemeInputKind = .field,
        caution: CautionState,
        description: String? = nil,
        descriptionIdentifier: String? = nil,
        status: ThemeInputStatus? = nil,
        reservesDescriptionLine: Bool = false,
        buttons: [ThemeInputButton] = [],
        @ViewBuilder content: () -> Content
    ) {
        let state: ThemeInputState
        let resolvedDescription: String?

        switch caution {
        case .none:
            state = .normal
            resolvedDescription = description
        case let .caution(caution):
            switch caution.type {
            case .error: state = .error
            case .warning: state = .warning
            case .regular: state = .normal
            }
            resolvedDescription = caution.text
        }

        self.init(
            kind: kind,
            state: state,
            description: resolvedDescription,
            descriptionIdentifier: descriptionIdentifier,
            status: status,
            reservesDescriptionLine: reservesDescriptionLine,
            buttons: buttons,
            content: content
        )
    }

    public var body: some View {
        VStack(spacing: .margin8) {
            form
                // Content never shows outside the border, also while the form resizes with an animation that its
                // content does not take part in. The content sits inside the form's padding, so a form at rest
                // shows no difference; the border stroke is drawn after the clip and stays whole
                .clipShape(RoundedRectangle(cornerRadius: .cornerRadius16, style: .continuous))
                // sits behind the content, so it only gets the taps that miss the field and the buttons
                .background {
                    Color.clear
                        .contentShape(Rectangle())
                        .onTapGesture { focusRequest += 1 }
                }
                .overlay(
                    RoundedRectangle(cornerRadius: .cornerRadius16, style: .continuous)
                        .stroke(state.borderColor, lineWidth: .heightOneDp)
                )

            if reservesDescriptionLine {
                // The slot keeps at least one caption line, so a one-line description does not move what follows
                ZStack(alignment: .topLeading) {
                    ThemeText(" ", style: .caption)
                        .hidden()
                        .accessibilityHidden(true)

                    // a new text replaces the old one with a fade when the caller animates the change
                    if let description, !description.isEmpty {
                        descriptionView(text: description, identified: false)
                            .id(description)
                            .transition(.opacity)
                    }
                }
                // one element for tests and VoiceOver, read as the current text, also while an old and a new one fade
                .modifier(SingleValueElement(text: description?.isEmpty == false ? description : nil, identifier: descriptionIdentifier))
            } else if let description, !description.isEmpty {
                descriptionView(text: description)
            }
        }
    }

    @ViewBuilder private var form: some View {
        switch kind {
        case .field:
            // An empty buttons group measures zero width, so PrimarySizedHStack reserves no trailing space
            PrimarySizedHStack(spacing: .margin16) {
                inputContent.frame(minHeight: .buttonSize32)
            } trailing: {
                buttonsGroup
            }
            .padding(.margin16)
            .frame(minHeight: .heightInput64)
        case .area:
            VStack(alignment: .trailing, spacing: .margin16) {
                inputContent.frame(maxWidth: .infinity, alignment: .topLeading)

                if status != nil || !buttons.isEmpty {
                    // one row whether or not a status shows, so the buttons keep their place when it comes or goes
                    HStack(spacing: .margin16) {
                        // overlaid, so an old and a new status cross-fade in place when the caller animates the change
                        ZStack(alignment: .leading) {
                            if let status {
                                statusView(status)
                                    .id(status.text)
                                    .transition(.opacity)
                            }
                        }
                        // one element for tests and VoiceOver, read as the current status, also while an old and a
                        // new one fade
                        .modifier(SingleValueElement(text: status?.text, identifier: status?.identifier))

                        Spacer(minLength: 0)
                        buttonsGroup
                    }
                    .frame(minHeight: status == nil ? nil : .buttonSize32)
                }
            }
            .padding(.margin16)
            .frame(minHeight: .heightInput64, alignment: .top)
        }
    }

    private var inputContent: some View {
        content
            .environment(\.isInsideThemeInput, true)
            .environment(\.themeInputFocusRequest, focusRequest)
    }

    private var buttonsGroup: some View {
        HStack(spacing: .margin12) {
            ForEach(buttons) { button in
                buttonView(button)
            }
        }
    }

    @ViewBuilder private func buttonView(_ button: ThemeInputButton) -> some View {
        let view = Group {
            switch button.kind {
            case let .icon(name):
                IconButton(icon: name, style: .secondary, size: .small) { button.action() }
            case let .text(text, style):
                ThemeButton(text: text, style: style, size: .small) { button.action() }
            }
        }

        if let identifier = button.identifier {
            view.accessibilityIdentifier(identifier)
        } else {
            view
        }
    }

    private func statusView(_ status: ThemeInputStatus) -> some View {
        HStack(spacing: .margin8) {
            ThemeImage(status.icon, size: .iconSize20)

            ThemeText(status.text, style: .subhead, colorStyle: status.colorStyle)
                .lineLimit(1)
        }
    }

    /// `identified`: the caption carries `descriptionIdentifier` itself; false where its container does
    @ViewBuilder private func descriptionView(text: String, identified: Bool = true) -> some View {
        let view = ThemeText(text, style: .caption, colorStyle: state.descriptionColorStyle)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, .margin16)

        if identified, let descriptionIdentifier {
            view.accessibilityIdentifier(descriptionIdentifier)
        } else {
            view
        }
    }
}

/// A value shown by a view that may hold an outgoing and an incoming copy of it during a fade: always one accessibility
/// element, static text labeled with the current value and named with `identifier` when there is one; hidden while
/// there is no value, so a copy fading out is never read. The modifiers apply unconditionally, so the view keeps one
/// identity and its content's transitions play when the value appears and goes
private struct SingleValueElement: ViewModifier {
    let text: String?
    let identifier: String?

    func body(content: Content) -> some View {
        content
            .accessibilityElement(children: .ignore)
            .accessibilityAddTraits(.isStaticText)
            .accessibilityLabel(text ?? "")
            // an empty identifier is no identifier
            .accessibilityIdentifier(identifier ?? "")
            .accessibilityHidden(text == nil)
    }
}

/// A short line at the leading end of an `.area` input's buttons row, such as the result of a check of its value.
public struct ThemeInputStatus: Equatable {
    public let icon: CustomStringConvertible
    public let text: String
    public let colorStyle: ColorStyle
    public let identifier: String?

    public init(icon: CustomStringConvertible, text: String, colorStyle: ColorStyle, identifier: String? = nil) {
        self.icon = icon
        self.text = text
        self.colorStyle = colorStyle
        self.identifier = identifier
    }

    public static func == (lhs: ThemeInputStatus, rhs: ThemeInputStatus) -> Bool {
        lhs.icon.description == rhs.icon.description && lhs.text == rhs.text && lhs.colorStyle == rhs.colorStyle && lhs.identifier == rhs.identifier
    }
}

public enum ThemeInputKind {
    case field
    case area
}

public enum ThemeInputState: Equatable {
    case normal
    case error
    case warning
    case success

    init(_ fieldCautionState: FieldCautionState) {
        switch fieldCautionState {
        case .none, .caution(.regular): self = .normal
        case .caution(.error): self = .error
        case .caution(.warning): self = .warning
        }
    }

    var borderColor: Color {
        switch self {
        case .normal: return .themeAndy
        case .error: return .themeLucian
        case .warning: return .themeJacob
        case .success: return .themeRemus
        }
    }

    var descriptionColorStyle: ColorStyle {
        switch self {
        case .normal: return .secondary
        case .error: return .red
        case .warning: return .warning
        case .success: return .green
        }
    }
}

private struct IsInsideThemeInputKey: EnvironmentKey {
    static let defaultValue = false
}

private struct ThemeInputFocusRequestKey: EnvironmentKey {
    static let defaultValue = 0
}

extension EnvironmentValues {
    var isInsideThemeInput: Bool {
        get { self[IsInsideThemeInputKey.self] }
        set { self[IsInsideThemeInputKey.self] = newValue }
    }

    /// Changes each time the enclosing `ThemeInput` is tapped outside its field and buttons
    var themeInputFocusRequest: Int {
        get { self[ThemeInputFocusRequestKey.self] }
        set { self[ThemeInputFocusRequestKey.self] = newValue }
    }
}

private struct ThemeInputFocusRequestModifier: ViewModifier {
    @Environment(\.themeInputFocusRequest) private var focusRequest
    let action: () -> Void

    func body(content: Content) -> some View {
        content.onChange(of: focusRequest) {
            action()
        }
    }
}

extension View {
    /// Runs `action` when the enclosing `ThemeInput` is tapped on its paddings, so the field inside can take focus
    func onThemeInputFocusRequest(_ action: @escaping () -> Void) -> some View {
        modifier(ThemeInputFocusRequestModifier(action: action))
    }
}
