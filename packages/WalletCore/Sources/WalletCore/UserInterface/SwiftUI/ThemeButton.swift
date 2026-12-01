import SwiftUI

public struct ThemeButton: View {
    private let title: Title
    var icon: String?
    var iconColorStyle: ColorStyle?
    var spinner: Bool = false
    // a determinate spinner, as a transaction in progress shows in the transaction list
    var progress: Double?
    var style: ThemeButton.Style = .primary
    var mode: ThemeButton.Mode = .solid
    var size: ThemeButton.Size = .medium
    let action: () -> Void

    @Environment(\.layoutDirection) var layoutDirection

    public init(
        text: String,
        icon: String? = nil,
        iconColorStyle: ColorStyle? = nil,
        spinner: Bool = false,
        progress: Double? = nil,
        style: ThemeButton.Style = .primary,
        mode: ThemeButton.Mode = .solid,
        size: ThemeButton.Size = .medium,
        action: @escaping () -> Void
    ) {
        self.init(title: .verbatim(text), icon: icon, iconColorStyle: iconColorStyle, spinner: spinner, progress: progress, style: style, mode: mode, size: size, action: action)
    }

    /// A key looked up in `bundle`'s strings, such as a chain package's own `Localizable.xcstrings`.
    public init(
        text: LocalizedStringKey,
        bundle: Bundle,
        icon: String? = nil,
        iconColorStyle: ColorStyle? = nil,
        spinner: Bool = false,
        progress: Double? = nil,
        style: ThemeButton.Style = .primary,
        mode: ThemeButton.Mode = .solid,
        size: ThemeButton.Size = .medium,
        action: @escaping () -> Void
    ) {
        self.init(title: .localized(text, bundle: bundle), icon: icon, iconColorStyle: iconColorStyle, spinner: spinner, progress: progress, style: style, mode: mode, size: size, action: action)
    }

    private init(
        title: Title,
        icon: String?,
        iconColorStyle: ColorStyle?,
        spinner: Bool,
        progress: Double?,
        style: ThemeButton.Style,
        mode: ThemeButton.Mode,
        size: ThemeButton.Size,
        action: @escaping () -> Void
    ) {
        self.title = title
        self.icon = icon
        self.iconColorStyle = iconColorStyle
        self.spinner = spinner
        self.progress = progress
        self.style = style
        self.mode = mode
        self.size = size
        self.action = action
    }

    /// with an icon, the icon + text block sits this far toward the leading edge; the paddings stay symmetric
    private static let iconContentShift: CGFloat = .margin4

    /// `offset(x:)` is not mirrored in right-to-left layouts, so the sign follows the layout direction
    private var contentOffset: CGFloat {
        guard icon != nil else {
            return 0
        }

        return layoutDirection == .rightToLeft ? Self.iconContentShift : -Self.iconContentShift
    }

    public var body: some View {
        Button(action: action) {
            HStack(spacing: size.iconSpacing) {
                if let progress {
                    ProgressView(value: max(0.1, progress))
                        .progressViewStyle(DeterminiteSpinnerStyle())
                        .frame(size: size.iconSize)
                        .spinning()
                } else if spinner {
                    // the design system's "icon / 24 / animated / loader": the pending ring of the transaction list,
                    // its ring drawn inside the icon box as the Figma glyph is
                    PendingLoaderRing()
                        .frame(size: size.spinnerSize)
                        .frame(size: size.iconSize)
                }

                if let icon {
                    Image(icon).buttonIcon(size: size.iconSize).foregroundColor(ifSet: iconColorStyle)
                }

                titleText
                    .font(size.textStyle.font)
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
                    .offset(x: 0, y: size.textOffset)
            }
            .offset(x: contentOffset)
        }
        .buttonStyle(ThemeButtonStyle(style: style, mode: mode, size: size))
    }

    private var titleText: Text {
        switch title {
        case let .verbatim(text): Text(text)
        case let .localized(key, bundle): Text(key, bundle: bundle)
        }
    }

    private struct ThemeButtonStyle: ButtonStyle {
        let style: ThemeButton.Style
        let mode: ThemeButton.Mode
        let size: ThemeButton.Size

        @Environment(\.isEnabled) var isEnabled

        func makeBody(configuration: Configuration) -> some View {
            configuration.label
                .frame(maxWidth: size == .medium ? .infinity : nil)
                .padding(.horizontal, size.horizontalPadding)
                .frame(height: size.size)
                .foregroundColor(ThemeButton.foregroundColor(style: style, mode: mode, size: size, isEnabled: isEnabled))
                .background(ThemeButton.backgroundColor(style: style, mode: mode, size: size, isEnabled: isEnabled))
                .clipShape(Capsule(style: .continuous))
                .themeButtonBorder(Capsule(style: .continuous), style: style, mode: mode, isEnabled: isEnabled)
                .opacity(configuration.isPressed ? 0.6 : 1)
                .animation(.easeOut(duration: 0.2), value: configuration.isPressed)
        }
    }
}

extension ThemeButton {
    /// What the button's label shows: a string as is, or a key looked up in a bundle.
    private enum Title {
        case verbatim(String)
        case localized(LocalizedStringKey, bundle: Bundle)
    }

    public enum Style {
        case primary
        case secondary
    }

    public enum Mode {
        case solid
        case transparent
    }

    public enum Size {
        case medium
        case small

        var textStyle: TextStyle {
            switch self {
            case .medium: return .headlineB
            case .small: return .captionSB
            }
        }

        var size: CGFloat {
            switch self {
            case .medium: return .buttonSize64
            case .small: return .buttonSize32
            }
        }

        var horizontalPadding: CGFloat {
            switch self {
            case .medium: return .margin40
            case .small: return .margin16
            }
        }

        /// the small text sits 1pt above center (7pt top, 9pt bottom), its icon stays centered
        var textOffset: CGFloat {
            switch self {
            case .medium: return 0
            case .small: return -1
            }
        }

        var iconSize: CGFloat {
            switch self {
            case .medium: return .iconSize24
            case .small: return .iconSize20
            }
        }

        /// the outer diameter of the loader ring inside the icon box: 20 of 24 in the Figma loader, scaled for small
        var spinnerSize: CGFloat {
            switch self {
            case .medium: return .iconSize20
            case .small: return .iconSize16
            }
        }

        var iconSpacing: CGFloat {
            switch self {
            case .medium: return .margin8
            case .small: return .margin4
            }
        }
    }

    static func foregroundColor(style: Style, mode: Mode, size: Size, isEnabled: Bool) -> Color {
        switch mode {
        case .solid:
            guard isEnabled else {
                return .themeAndy
            }

            switch (style, size) {
            case (.primary, _): return .themeWhite
            case (.secondary, .medium): return .themeLawrence
            case (.secondary, .small): return .themeLeah
            }
        case .transparent:
            guard isEnabled else {
                return .themeAndy
            }

            switch style {
            case .primary: return .themeBrand
            case .secondary: return .themeLeah
            }
        }
    }

    static func backgroundColor(style: Style, mode: Mode, size: Size, isEnabled: Bool) -> Color {
        switch mode {
        case .solid:
            guard isEnabled else {
                return .themeBlade
            }

            switch style {
            case .primary: return .themeBrand
            case .secondary:
                switch size {
                case .medium: return .themeLeah
                case .small: return .themeBlade
                }
            }
        case .transparent: return .clear
        }
    }

    static func borderColor(style: Style, mode: Mode, isEnabled: Bool) -> Color? {
        switch mode {
        case .solid: return nil
        case .transparent:
            guard isEnabled else {
                return .themeAndy
            }

            switch style {
            case .primary: return .themeBrand
            case .secondary: return .themeAndy
            }
        }
    }
}

extension View {
    func themeButtonBorder(_ shape: some InsettableShape, style: ThemeButton.Style, mode: ThemeButton.Mode, isEnabled: Bool) -> some View {
        overlay {
            if let borderColor = ThemeButton.borderColor(style: style, mode: mode, isEnabled: isEnabled) {
                shape.strokeBorder(borderColor, lineWidth: .heightOneDp)
            }
        }
    }
}
