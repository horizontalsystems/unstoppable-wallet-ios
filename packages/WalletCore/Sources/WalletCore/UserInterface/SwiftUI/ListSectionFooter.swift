import SwiftUI

public struct ListSectionFooter: View {
    private let text: String

    public init(text: String) {
        self.text = text
    }

    public var body: some View {
        Text(text)
            .themeSubhead2()
            .padding(EdgeInsets(top: .margin12, leading: .margin16, bottom: 0, trailing: .margin16))
    }
}
