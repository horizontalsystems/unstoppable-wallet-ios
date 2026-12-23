import SwiftUI
import WalletCore

struct ShieldSendView: View {
    private let sendData: SendData
    private let onSuccess: (() -> Void)?

    @Environment(\.presentationMode) private var presentationMode

    init(sendData: SendData, onSuccess: (() -> Void)? = nil) {
        self.sendData = sendData
        self.onSuccess = onSuccess
    }

    var body: some View {
        ThemeView {
            RegularSendView(sendData: sendData, title: "send.confirmation.shield_title".localized) {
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
