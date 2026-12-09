import SwiftUI
import WalletCore

struct ZcashWalletTokenView: View {
    @StateObject var viewModel: ZcashWalletTokenViewModel

    init(wallet: Wallet, adapter: ZcashAdapter) {
        _viewModel = StateObject(wrappedValue: ZcashWalletTokenViewModel(adapter: adapter, wallet: wallet))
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
                        if !viewModel.wallet.account.watchAccount, viewModel.fundsSpendable, viewModel.zCashBalanceData.transparent > ZcashAdapter.minimalThreshold {
                            view(transparent: viewModel.zCashBalanceData.transparent)
                            HorizontalDivider()
                        }

                        if !viewModel.wallet.account.watchAccount, viewModel.fundsSpendable, ZcashMigrator.migrationEnabled, viewModel.ironwoodActive, viewModel.zCashBalanceData.orchard > ZcashAdapter.minimalThreshold {
                            view(orchard: viewModel.zCashBalanceData.orchard)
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
                MiddleTextIcon(text: String(localized: "balance.token.transparent", bundle: .module))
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
                Coordinator.shared.present(type: .bottomSheet) { isPresented in
                    BottomSheetView(
                        items: [
                            .title(
                                icon: ThemeImage.shieldOff,
                                title: String(localized: "balance.token.transparent.info.title", bundle: .module)
                            ),
                            .text(text: String(localized: "balance.token.transparent.info.description", bundle: .module)),
                            .buttonGroup(.init(buttons: [
                                    .init(style: .secondary, title: "button.cancel".localized) {
                                        isPresented.wrappedValue = false
                                    },
                                    .init(style: .primary, title: String(localized: "balance.token.shield", bundle: .module)) {
                                        isPresented.wrappedValue = false

                                        Coordinator.shared.present { _ in
                                            ThemeNavigationStack {
                                                ShieldSendView(amount: viewModel.zCashBalanceData.transparent, address: viewModel.ownAddress)
                                            }
                                        }
                                    },
                                ],
                                alignment: .horizontal)),
                        ]
                    )
                }
            }
        )
    }

    private func view(orchard: Decimal) -> some View {
        Cell(
            middle: {
                MiddleTextIcon(text: ComponentText(text: String(localized: "balance.token.migration.required", bundle: .module), colorStyle: .warning))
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
                Coordinator.shared.present(type: .bottomSheet) { isPresented in
                    BottomSheetView(
                        items: [
                            .title(
                                icon: ThemeImage.warning,
                                title: String(localized: "balance.token.migration.detected.title", bundle: .module)
                            ),
                            .text(text: String(localized: "balance.token.migration.detected.description", bundle: .module)),
                            .buttonGroup(.init(buttons: [
                                    .init(style: .secondary, title: "button.cancel".localized) {
                                        isPresented.wrappedValue = false
                                    },
                                    .init(style: .primary, title: String(localized: "balance.token.migrate", bundle: .module)) {
                                        isPresented.wrappedValue = false

                                        Coordinator.shared.present { _ in
                                            ThemeNavigationStack {
                                                MigrationSendView()
                                            }
                                        }
                                    },
                                ],
                                alignment: .horizontal)),
                        ]
                    )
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
                let blockchain = viewModel.wallet.token.blockchain

                guard let provider = ZcashPlugin.shared.birthdayInputProvider(blockchainType: blockchain.type) else {
                    return
                }

                Coordinator.shared.present { _ in
                    BirthdayInputView(blockchain: blockchain, initialHeight: birthdayHeight, provider: provider) { birthdayHeight in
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
