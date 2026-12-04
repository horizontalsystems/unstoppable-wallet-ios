import SwiftUI
import WalletCore

/// The token page of a Zano wallet: the common top, then the birthday height the wallet scans from, which the user
/// changes to rescan.
struct ZanoWalletTokenView: View {
    @StateObject var viewModel: ZanoWalletTokenViewModel

    init(wallet: Wallet, restoreSettingsManager: RestoreSettingsManager, adapterManager: AdapterManager) {
        _viewModel = StateObject(wrappedValue: ZanoWalletTokenViewModel(wallet: wallet, restoreSettingsManager: restoreSettingsManager, adapterManager: adapterManager))
    }

    var body: some View {
        // a Zano wallet is never a watch account, so the toolbar stays empty
        ToolbarWalletTokenView(wallet: viewModel.wallet) { walletTokenViewModel, transactionsViewModel in
            ViewWithTransactionList(
                transactionListStatus: transactionsViewModel.transactionListStatus,
                content: {
                    VStack(spacing: 0) {
                        WalletTokenTopView(viewModel: walletTokenViewModel)

                        birthdayView(birthdayHeight: viewModel.birthdayHeight)
                        HorizontalDivider()
                    }
                    .listRowBackground(Color.clear)
                    .listRowInsets(EdgeInsets())
                    .listRowSeparator(.hidden)
                },
                transactionList: {
                    TransactionsView(viewModel: transactionsViewModel, statPage: .tokenPage)
                }
            )
        }
    }

    private func birthdayView(birthdayHeight: Int) -> some View {
        Cell(
            middle: {
                MiddleTextIcon(text: "birthday_height.title".localized)
            },
            right: {
                HStack(spacing: .margin12) {
                    ThemeText(String(birthdayHeight), style: .subheadSB)
                        .multilineTextAlignment(.trailing)

                    ThemeImage("arrow_b_right", size: .iconSize20)
                }
            },
            action: {
                let blockchain = viewModel.wallet.token.blockchain

                Coordinator.shared.present { _ in
                    BirthdayInputView(blockchain: blockchain, initialHeight: birthdayHeight, provider: ZanoBirthdayInputProvider()) { birthdayHeight in
                        viewModel.onChange(birthdayHeight: birthdayHeight)
                    }
                }
            }
        )
        .accessibilityIdentifier(TestTags.tokenBirthdayHeight)
    }
}
