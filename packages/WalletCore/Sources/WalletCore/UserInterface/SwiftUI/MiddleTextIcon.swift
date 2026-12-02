import SwiftUI

public struct MiddleTextIcon: View {
    var text: CustomStringConvertible
    var icon: String?

    public init(text: CustomStringConvertible, icon: String? = nil) {
        self.text = text
        self.icon = icon
    }

    public var body: some View {
        HStack(spacing: .margin8) {
            ThemeText(text, style: .subhead)
                .multilineTextAlignment(.leading)

            if let icon {
                ThemeImage(icon, size: .iconSize20)
            }
        }
    }
}
