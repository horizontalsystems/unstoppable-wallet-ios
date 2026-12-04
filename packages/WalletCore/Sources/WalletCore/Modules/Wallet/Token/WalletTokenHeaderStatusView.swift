import SwiftUI

public struct WalletTokenHeaderStatusView: View {
    @ObservedObject var viewModel: WalletTokenViewModel

    public var body: some View {
        switch viewModel.state {
        case .syncing, .customSyncing:
            LoaderIcon(size: .iconSize20)
        case .notSynced:
            if viewModel.isReachable {
                Image("warning_filled").icon(size: .iconSize20, colorStyle: .red)
                    .tappablePadding(.margin12) {
                        Coordinator.shared.presentBalanceError(wallet: viewModel.wallet, state: viewModel.state)
                    }
            }
        default: EmptyView()
        }
    }
}
