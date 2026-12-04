import SwiftUI

public struct RightTextIcon: View {
    var text: CustomStringConvertible
    var icon: CustomStringConvertible?

    public init(text: CustomStringConvertible, icon: CustomStringConvertible? = nil) {
        self.text = text
        self.icon = icon
    }

    public var body: some View {
        HStack(spacing: .margin12) {
            ThemeText(text, style: .subheadSB)
                .multilineTextAlignment(.trailing)

            if let icon {
                ThemeImage(icon, size: .iconSize20)
            }
        }
    }
}
