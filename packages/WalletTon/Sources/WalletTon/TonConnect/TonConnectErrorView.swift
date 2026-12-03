import MarketKit
import SwiftUI
import WalletCore

struct TonConnectErrorView: View {
    let requestError: TonConnectSendTransactionRequestError

    @Environment(\.presentationMode) private var presentationMode

    var body: some View {
        ThemeNavigationStack {
            ThemeView {
                BottomGradientWrapper {
                    VStack {
                        AlertCardView(.init(text: String(localized: "ton_connect.invalid_transaction", bundle: .module), type: .critical, style: .inline))
                        Spacer()
                    }
                    .padding(.top, .margin12)
                    .padding(.horizontal, .margin16)
                } bottomContent: {
                    ThemeButton(text: "button.close".localized, style: .secondary) {
                        presentationMode.wrappedValue.dismiss()
                    }
                }
            }
            .navigationTitle(requestError.app.manifest.name)
            .navigationBarTitleDisplayMode(.inline)
        }
    }
}
