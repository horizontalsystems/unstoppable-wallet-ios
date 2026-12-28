import Foundation
import SwiftUI
import WalletBitcoin
import WalletCore

struct BitcoinWalletTokenView: View {
    @StateObject var viewModel: BitcoinWalletTokenViewModel

    private let wallet: Wallet

    init(wallet: Wallet, service: BitcoinTokenPageService) {
        _viewModel = StateObject(wrappedValue: BitcoinWalletTokenViewModel(service: service))
        self.wallet = wallet
    }

    var body: some View {
        ToolbarWalletTokenView(wallet: wallet) { walletTokenViewModel, transactionsViewModel in
            ViewWithTransactionList(
                transactionListStatus: transactionsViewModel.transactionListStatus,
                content: {
                    Group {
                        WalletTokenTopView(viewModel: walletTokenViewModel).themeListTopView()
                        view(locked: viewModel.balance.locked)
                    }
                },
                transactionList: {
                    TransactionsView(viewModel: transactionsViewModel, statPage: .tokenPage)
                }
            )
        }
    }

    @ViewBuilder private func view(locked: Decimal) -> some View {
        if locked != 0 {
            view(
                value: locked,
                title: "balance.token.locked".localized,
                info: .init(
                    title: "balance.token.locked.info.title".localized,
                    description: "balance.token.locked.info.description".localized
                )
            )
            .listRowBackground(Color.clear)
            .listRowInsets(EdgeInsets())
            .listRowSeparator(.hidden)
        }
    }

    @ViewBuilder private func view(value: Decimal, title: String, info: InfoDescription) -> some View {
        if value != 0 {
            WalletInfoView.infoView(
                title: title,
                info: info,
                value: infoAmount(value: value)
            )

            HorizontalDivider()
        }
    }

    private func infoAmount(value: Decimal) -> WalletInfoView.ValueFormatStyle {
        viewModel.balanceHidden
            ? .hiddenAmount
            : .fullAmount(AppValue(token: wallet.token, value: value))
    }
}
