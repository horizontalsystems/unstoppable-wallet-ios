import SwiftUI
import WalletCore
import WalletMonero

/// The token page of a Monero wallet: the common top (with a warning on a watch wallet), the active account, then the
/// birthday height the wallet scans from, which the user changes to rescan.
struct MoneroWalletTokenView: View {
    @StateObject var viewModel: MoneroWalletTokenViewModel

    private let wallet: Wallet
    private let birthdayInputProvider: IBirthdayInputProvider

    init(wallet: Wallet, service: MoneroTokenPageService, birthdayInputProvider: IBirthdayInputProvider) {
        _viewModel = StateObject(wrappedValue: MoneroWalletTokenViewModel(service: service))
        self.wallet = wallet
        self.birthdayInputProvider = birthdayInputProvider
    }

    var body: some View {
        BaseWalletTokenView(wallet: wallet) { walletTokenViewModel, transactionsViewModel in
            ViewWithTransactionList(
                transactionListStatus: transactionsViewModel.transactionListStatus,
                content: {
                    VStack(spacing: 0) {
                        WalletTokenTopView(viewModel: walletTokenViewModel) {
                            if case .moneroWatchAccount = wallet.account.type {
                                AlertCardView(.init(text: "watch_address.monero_warning.description".localized))
                                    .padding(16)
                            }
                        }

                        accountView()
                        HorizontalDivider()

                        view(birthdayHeight: viewModel.birthdayHeight)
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

    private func accountView() -> some View {
        Cell(
            middle: {
                MiddleTextIcon(text: "monero.account".localized)
            },
            right: {
                RightTextIcon(text: viewModel.activeAccountTitle, icon: "arrow_b_right")
            },
            action: {
                let service = viewModel.service

                Coordinator.shared.present { isPresented in
                    MoneroAccountsView(wallet: wallet, service: service, isPresented: isPresented)
                }
            }
        )
    }

    private func view(birthdayHeight: Int) -> some View {
        Cell(
            middle: {
                MiddleTextIcon(text: "birthday_height.title".localized)
            },
            right: {
                RightTextIcon(text: String(birthdayHeight), icon: "arrow_b_right")
            },
            action: {
                let blockchain = wallet.token.blockchain

                Coordinator.shared.present { _ in
                    BirthdayInputView(blockchain: blockchain, initialHeight: birthdayHeight, provider: birthdayInputProvider) { birthdayHeight in
                        viewModel.onChange(birthdayHeight: birthdayHeight)
                    }
                }
            }
        )
    }
}
