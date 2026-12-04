import SwiftUI
import WalletCore

struct MoneroReceiveAddressView: View {
    @StateObject var viewModel: MoneroReceiveAddressViewModel
    private var onDismiss: (() -> Void)?

    @Environment(\.presentationMode) private var presentationMode

    init(wallet: Wallet, onDismiss: (() -> Void)? = nil) {
        self.onDismiss = onDismiss
        let service = MoneroReceiveAddressService(wallet: wallet)

        _viewModel = StateObject(
            wrappedValue: MoneroReceiveAddressViewModel(
                service: service,
                viewItemFactory: ReceiveAddressViewItemFactory()
            )
        )
    }

    var body: some View {
        BaseReceiveAddressView(viewModel: viewModel, content: { [weak viewModel] in
            if let viewModel,
               let subAddressesData = viewModel.subAddresses.data,
               let subAddresses = subAddressesData,
               !subAddresses.isEmpty
            {
                NavigationLink(destination: {
                    UsedAddressesView(
                        coinName: viewModel.coinName,
                        title: String(localized: "deposit.subaddresses.title", bundle: .module),
                        description: String(localized: "deposit.subaddresses.description", bundle: .module),
                        hasChangeAddresses: false,
                        usedAddresses: [.external: subAddresses],
                        onDismiss: onDismiss ?? { presentationMode.wrappedValue.dismiss() }
                    )
                }) {
                    Cell(
                        middle: { ThemeText(String(localized: "deposit.subaddresses.title", bundle: .module), style: .subhead) },
                        right: { Image.disclosureIcon }
                    )
                }
                .buttonStyle(CellButtonStyle())
            }
        }, onDismiss: onDismiss)
    }
}
