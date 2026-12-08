import SwiftUI

public struct AlertCardView: View {
    public static let defaultIcon = "warning_filled"
    private let iconName: String
    private let title: String?
    private let text: ThemeText.TextType
    private let type: CardType
    private let style: Style

    public init(_ item: AlertCardViewItem) {
        iconName = item.icon
        title = item.style == .inline ? nil : (item.title ?? item.type.defaultTitle)
        text = item.text
        type = item.type
        style = item.style
    }

    public init(caution: CautionNew, style: Style = .structured) {
        iconName = Self.defaultIcon
        title = style == .inline ? nil : caution.title
        text = .plain(caution.text)
        type = .init(cautionType: caution.type)
        self.style = style
    }

    public var body: some View {
        VStack(alignment: .center, spacing: 8) {
            if let title {
                titleView(title: title)
            }

            textView()
        }
        .padding(.vertical, .margin16)
        .padding(.horizontal, .margin24)
        .overlay(
            RoundedRectangle(cornerRadius: .cornerRadius16, style: .continuous).stroke(type.borderColor, lineWidth: .heightOneDp)
        )
    }

    func titleView(title: String) -> some View {
        HStack(alignment: .center, spacing: 8) {
            Image(iconName).icon(size: .iconSize20, colorStyle: type.colorStyle)

            ThemeText(title, style: .headline2, colorStyle: type.colorStyle)
        }
        .padding(.trailing, .margin10)
    }

    func textView() -> some View {
        HStack(alignment: .center, spacing: 12) {
            if style == .inline {
                Image(iconName).icon(size: .iconSize20, colorStyle: type.colorStyle)
            }

            Group {
                switch text {
                case let .plain(text): ThemeText(text, style: .subheadR, colorStyle: type.textColorStyle)
                case let .attributed(text): ThemeText(text, style: .subheadR, colorStyle: type.textColorStyle)
                }
            }
            .multilineTextAlignment(style.textAlignment)
            .frame(maxWidth: .infinity, alignment: style.alignment)
        }
    }
}

public extension AlertCardView {
    enum CardType: Equatable {
        case regular
        case caution
        case critical

        init(cautionType: CautionType) {
            switch cautionType {
            case .regular: self = .regular
            case .warning: self = .caution
            case .error: self = .critical
            }
        }

        var colorStyle: ColorStyle {
            switch self {
            case .regular: return .secondary
            case .caution: return .warning
            case .critical: return .red
            }
        }

        var borderColor: Color {
            switch self {
            case .regular: return .themeBlade
            default: return colorStyle.color
            }
        }

        var textColorStyle: ColorStyle {
            switch self {
            case .regular: return .andy
            case .caution, .critical: return .primary
            }
        }

        var defaultTitle: String? {
            switch self {
            case .regular: return nil
            case .caution: return "alert_card.title.caution".localized
            case .critical: return "alert_card.title.critical".localized
            }
        }
    }

    enum Style: Equatable {
        case inline
        case structured

        var textAlignment: TextAlignment {
            switch self {
            case .inline: return .leading
            case .structured: return .center
            }
        }

        var alignment: Alignment {
            switch self {
            case .inline: return .leading
            case .structured: return .center
            }
        }
    }
}

public struct AlertCardViewItem: Equatable {
    let icon: String
    let title: String?
    let text: ThemeText.TextType
    let type: AlertCardView.CardType
    let style: AlertCardView.Style

    public init(icon: String = AlertCardView.defaultIcon, title: String? = nil, text: String, type: AlertCardView.CardType = .caution, style: AlertCardView.Style = .structured) {
        self.init(icon: icon, title: title, text: .plain(text), type: type, style: style)
    }

    init(icon: String = AlertCardView.defaultIcon, title: String? = nil, text: AttributedString, type: AlertCardView.CardType = .caution, style: AlertCardView.Style = .structured) {
        self.init(icon: icon, title: title, text: .attributed(text), type: type, style: style)
    }

    init(icon: String = AlertCardView.defaultIcon, title: String? = nil, text: ThemeText.TextType, type: AlertCardView.CardType = .caution, style: AlertCardView.Style = .structured) {
        self.icon = icon
        self.title = title
        self.text = text
        self.type = type
        self.style = style
    }
}
