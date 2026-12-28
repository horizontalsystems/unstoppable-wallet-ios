import SwiftUI
import WalletCore
import WalletThorChain

struct ThorChainWalletTokenView: View {
    @StateObject private var viewModel: ThorChainWalletTokenViewModel

    private let wallet: Wallet
    private let service: ThorChainBondService

    init(wallet: Wallet, service: ThorChainBondService) {
        _viewModel = StateObject(wrappedValue: ThorChainWalletTokenViewModel(service: service))
        self.wallet = wallet
        self.service = service
    }

    var body: some View {
        ToolbarWalletTokenView(wallet: wallet) { walletTokenViewModel, transactionsViewModel in
            ViewWithTransactionList(
                transactionListStatus: transactionsViewModel.transactionListStatus,
                content: {
                    // one row: the list fills the space above its top row, and would take a second one for the top as well
                    VStack(spacing: 0) {
                        WalletTokenTopView(viewModel: walletTokenViewModel)
                        bondedView()
                    }
                    .bondListRow()
                },
                transactionList: {
                    TransactionsView(viewModel: transactionsViewModel, statPage: .tokenPage)
                }
            )
        }
    }

    /// Shown at zero too: it is the way into bonding.
    private func bondedView() -> some View {
        VStack(spacing: 0) {
            Cell(
                middle: {
                    MiddleTextIcon(text: "thorchain.bond.bonded".localized)
                },
                right: {
                    RightTextIcon(text: ComponentText(text: bondedValue.formatted, colorStyle: .primary), icon: "arrow_b_right")
                },
                action: {
                    Coordinator.shared.present { isPresented in
                        ThorChainBondsView(service: service, isPresented: isPresented)
                    }
                }
            )
            .accessibilityIdentifier(TestTags.tokenBonded)

            HorizontalDivider()
        }
    }

    private var bondedValue: WalletInfoView.ValueFormatStyle {
        if viewModel.balanceHidden {
            return .hiddenAmount
        }

        return viewModel.bonded.map { .fullAmount(AppValue(token: wallet.token, value: $0)) } ?? .unknown
    }
}
