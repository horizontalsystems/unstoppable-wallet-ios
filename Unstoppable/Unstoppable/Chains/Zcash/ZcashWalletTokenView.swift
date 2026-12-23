import SwiftUI
import WalletCore
import WalletZcash

struct ZcashWalletTokenView: View {
    @StateObject var viewModel: ZcashWalletTokenViewModel

    private let birthdayInputProvider: IBirthdayInputProvider

    init(wallet: Wallet, service: ZcashTokenPageService, birthdayInputProvider: IBirthdayInputProvider) {
        _viewModel = StateObject(wrappedValue: ZcashWalletTokenViewModel(wallet: wallet, service: service))
        self.birthdayInputProvider = birthdayInputProvider
    }

    var body: some View {
        ToolbarWalletTokenView(wallet: viewModel.wallet) { walletTokenViewModel, transactionsViewModel in
            ViewWithTransactionList(
                transactionListStatus: transactionsViewModel.transactionListStatus,
                content: {
                    VStack(spacing: 0) {
                        WalletTokenTopView(viewModel: walletTokenViewModel)

                        view(birthdayHeight: viewModel.birthdayHeight)
                        HorizontalDivider()

                        // spend actions stay hidden while the SDK is not willing to state a spendable value (mask, recovery);
                        // a viewing key can neither shield nor migrate, so a watch account never shows them
                        if !viewModel.wallet.account.watchAccount, viewModel.fundsSpendable, viewModel.balance.transparent > viewModel.service.rowThreshold {
                            view(transparent: viewModel.balance.transparent)
                            HorizontalDivider()
                        }

                        if !viewModel.wallet.account.watchAccount, viewModel.fundsSpendable, viewModel.service.migrationEnabled, viewModel.ironwoodActive, viewModel.balance.orchard > viewModel.service.rowThreshold {
                            view(orchard: viewModel.balance.orchard)
                            HorizontalDivider()
                        }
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

    private func view(transparent: Decimal) -> some View {
        Cell(
            middle: {
                MiddleTextIcon(text: "balance.token.transparent".localized)
            },
            right: {
                RightTextIcon(
                    text: ComponentText(
                        text: infoAmount(value: transparent).formatted,
                        colorStyle: .warning
                    ),
                    icon: ComponentImage("warning_filled", colorStyle: .warning)
                )
            },
            action: {
                let service = viewModel.service

                ZcashPrompts.presentShield(
                    title: "balance.token.transparent.info.title".localized,
                    description: "balance.token.transparent.info.description".localized
                ) {
                    service.shieldSendData()
                }
            }
        )
    }

    private func view(orchard: Decimal) -> some View {
        Cell(
            middle: {
                MiddleTextIcon(text: ComponentText(text: "balance.token.migration.required".localized, colorStyle: .warning))
            },
            right: {
                RightTextIcon(
                    text: ComponentText(
                        text: infoAmount(value: orchard).formatted,
                        colorStyle: .warning
                    ),
                    icon: ComponentImage("warning_filled", colorStyle: .warning)
                )
            },
            action: {
                ZcashPrompts.presentMigration(sendData: viewModel.service.migrationSendData())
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
                let blockchain = viewModel.wallet.token.blockchain

                Coordinator.shared.present { _ in
                    BirthdayInputView(blockchain: blockchain, initialHeight: birthdayHeight, provider: birthdayInputProvider) { birthdayHeight in
                        viewModel.onChange(birthdayHeight: birthdayHeight)
                    }
                }
            }
        )
    }

    private func infoAmount(value: Decimal) -> WalletInfoView.ValueFormatStyle {
        viewModel.balanceHidden
            ? .hiddenAmount
            : .fullAmount(AppValue(token: viewModel.wallet.token, value: value))
    }
}
