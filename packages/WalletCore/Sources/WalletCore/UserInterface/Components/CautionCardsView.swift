import SwiftUI

/// One alert card per caution, without a stack of its own: the enclosing block spaces them.
/// A structured card without its own title shows its type's default title.
struct CautionCardsView: View {
    let cautions: [CautionNew]
    var style: AlertCardView.Style = .structured
    var identifier: String?

    var body: some View {
        ForEach(cautions.indices, id: \.self) { index in
            let caution = cautions[index]

            AlertCardView(.init(title: caution.title, text: caution.text, type: .init(cautionType: caution.type), style: style))
                .accessibilityElement(children: .combine)
                .withIdentifier(identifier)
                .transition(.opacity)
        }
    }
}
