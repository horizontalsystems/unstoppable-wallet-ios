import SwiftUI

public struct ThemeText: View {
    private let text: Content
    private let style: TextStyle
    private let colorStyle: ColorStyle
    private let dimmed: Bool

    public init(_ text: CustomStringConvertible, style: TextStyle, colorStyle: ColorStyle? = nil, dimmed: Bool = false) {
        if let componentText = text as? ComponentText {
            self.text = .text(.plain(componentText.text))
            self.style = style
            self.colorStyle = componentText.colorStyle ?? colorStyle ?? style.defaultColorStyle
            self.dimmed = dimmed || componentText.dimmed
        } else if let componentText = text as? AttibutedComponentText {
            self.text = .text(.attributed(componentText.text))
            self.style = style
            self.colorStyle = colorStyle ?? style.defaultColorStyle
            self.dimmed = dimmed
        } else {
            self.text = .text(.plain(text.description))
            self.style = style
            self.colorStyle = colorStyle ?? style.defaultColorStyle
            self.dimmed = dimmed
        }
    }

    public init(_ attributedString: AttributedString, style: TextStyle, colorStyle: ColorStyle? = nil, dimmed: Bool = false) {
        text = .text(.attributed(attributedString))
        self.style = style
        self.colorStyle = colorStyle ?? style.defaultColorStyle
        self.dimmed = dimmed
    }

    /// A key looked up in `bundle`'s strings, such as a chain package's own `Localizable.xcstrings`.
    public init(_ key: LocalizedStringKey, bundle: Bundle, style: TextStyle, colorStyle: ColorStyle? = nil, dimmed: Bool = false) {
        text = .localized(key, bundle: bundle)
        self.style = style
        self.colorStyle = colorStyle ?? style.defaultColorStyle
        self.dimmed = dimmed
    }

    init(_ text: TextType, style: TextStyle, colorStyle: ColorStyle? = nil, dimmed: Bool = false) {
        self.text = .text(text)
        self.style = style
        self.colorStyle = colorStyle ?? style.defaultColorStyle
        self.dimmed = dimmed
    }

    public var body: some View {
        Group {
            switch text {
            case let .text(.plain(text)): Text(text)
            case let .text(.attributed(text)): Text(text)
            case let .localized(key, bundle): Text(key, bundle: bundle)
            }
        }
        .font(style.font)
        .foregroundColor(colorStyle.color(dimmed: dimmed))
    }
}

extension ThemeText {
    enum TextType: Equatable {
        case plain(String)
        case attributed(AttributedString)
    }

    /// What the view draws: a `TextType`, or a key looked up in a bundle.
    private enum Content {
        case text(TextType)
        case localized(LocalizedStringKey, bundle: Bundle)
    }
}
