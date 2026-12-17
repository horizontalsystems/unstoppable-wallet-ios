import SwiftUI

/// The recipient row of a send form: the placeholder, the address, or a contact's name over its address, with the
/// selector arrow. Drawn by Send and by the CrossPay tab of Swap; the caller's button handles the tap.
struct SendRecipientView: View {
    let recipient: Recipient

    var body: some View {
        HStack(spacing: .margin16) {
            // a 32 glyph centred in the 40 column of the token icon above, as on Android
            ThemeImage(icon, size: .iconSize32)
                .frame(width: .iconSize40, height: .iconSize40)

            HStack(spacing: .margin8) {
                content()

                ThemeImage("arrow_s_down", size: .iconSize20, colorStyle: .primary)
            }

            Spacer()
        }
    }

    private var icon: String {
        switch recipient {
        case .contact: return "user_filled"
        case .placeholder, .address: return "wallet_filled"
        }
    }

    @ViewBuilder private func content() -> some View {
        switch recipient {
        case let .placeholder(text):
            ThemeText(text, style: .headline1, colorStyle: .primary)
                .multilineTextAlignment(.leading)
                .lineLimit(2)
        case let .address(address, risky):
            // an address too long for two lines loses its middle, so both its ends stay readable
            ThemeText(address, style: .headline1, colorStyle: risky ? .red : .primary)
                .multilineTextAlignment(.leading)
                .lineLimit(2)
                .truncationMode(.middle)
        case let .contact(name, address, risky):
            VStack(alignment: .leading, spacing: 0) {
                ThemeText(name, style: .headline1)
                    .lineLimit(1)
                ThemeText(address.shortened, style: .body, colorStyle: risky ? .red : .secondary)
                    .lineLimit(1)
            }
        }
    }
}

extension SendRecipientView {
    enum Recipient: Equatable {
        case placeholder(String)
        case address(String, risky: Bool)
        case contact(name: String, address: String, risky: Bool)
    }
}
