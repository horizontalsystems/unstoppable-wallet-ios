import SwiftUI
import WalletCore

struct MigrationSendView: View {
    private let sendData: SendData

    @Environment(\.presentationMode) private var presentationMode

    init(sendData: SendData) {
        self.sendData = sendData
    }

    var body: some View {
        ThemeView {
            RegularSendView(sendData: sendData) {
                HudHelper.instance.show(banner: .sent)
                presentationMode.wrappedValue.dismiss()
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
