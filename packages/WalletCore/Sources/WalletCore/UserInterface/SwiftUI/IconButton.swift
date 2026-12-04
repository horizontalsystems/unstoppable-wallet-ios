import SwiftUI

public struct IconButton: View {
    let icon: String
    var iconColorStyle: ColorStyle?
    var style: ThemeButton.Style = .primary
    var mode: ThemeButton.Mode = .solid
    var size: ThemeButton.Size = .medium
    let action: () -> Void

    public init(
        icon: String, iconColorStyle: ColorStyle? = nil, style: ThemeButton.Style = .primary, mode: ThemeButton.Mode = .solid, size: ThemeButton.Size = .medium,
        action: @escaping () -> Void
    ) {
        self.icon = icon
        self.iconColorStyle = iconColorStyle
        self.style = style
        self.mode = mode
        self.size = size
        self.action = action
    }

    public var body: some View {
        Button(action: action) {
            Image(icon).buttonIcon(size: size.iconSize).foregroundColor(ifSet: iconColorStyle)
        }
        .buttonStyle(Style(style: style, mode: mode, size: size))
    }

    private struct Style: ButtonStyle {
        let style: ThemeButton.Style
        let mode: ThemeButton.Mode
        let size: ThemeButton.Size

        @Environment(\.isEnabled) private var isEnabled

        func makeBody(configuration: Configuration) -> some View {
            configuration.label
                .frame(size: size.size)
                .foregroundColor(ThemeButton.foregroundColor(style: style, mode: mode, size: size, isEnabled: isEnabled))
                .background(ThemeButton.backgroundColor(style: style, mode: mode, size: size, isEnabled: isEnabled))
                .clipShape(Circle())
                .themeButtonBorder(Circle(), style: style, mode: mode, isEnabled: isEnabled)
                .opacity(configuration.isPressed ? 0.6 : 1)
                .animation(.easeOut(duration: 0.2), value: configuration.isPressed)
        }
    }
}
