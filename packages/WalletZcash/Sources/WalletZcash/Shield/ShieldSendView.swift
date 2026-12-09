import SwiftUI
import WalletCore
import ZODLSwiftWalletSDK

struct ShieldSendView: View {
    private let sendData: SendData
    private let onSuccess: (() -> Void)?

    @Environment(\.presentationMode) private var presentationMode

    init(amount: Decimal, address: String?, onSuccess: (() -> Void)? = nil) {
        let recipient = address.flatMap { try? Recipient($0, network: ZcashAdapter.networkType) }

        sendData = .zcashShield(amount: amount, recipient: recipient, memo: nil)
        self.onSuccess = onSuccess
    }

    var body: some View {
        ThemeView {
            RegularSendView(sendData: sendData, title: String(localized: "send.confirmation.shield_title", bundle: .module)) {
                HudHelper.instance.show(banner: .sent)
                presentationMode.wrappedValue.dismiss()
                onSuccess?()
            }
        }
        .toolbar {
            ToolbarItem(placement: .cancellationAction) {
                Button(action: {
                    presentationMode.wrappedValue.dismiss()
                }) {
                    Image("close")
                }
            }
        }
    }
}
