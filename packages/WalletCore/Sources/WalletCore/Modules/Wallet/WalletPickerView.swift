import MarketKit
import SwiftUI

/// Reusable wallet picker; caller owns the navigation.
struct WalletPickerView: View {
    @ObservedObject var viewModel: SendTokenListViewModel
    @Binding var searchText: String
    @Binding var blockchainFilter: SendTokenListViewModel.BlockchainFilter?

    let onSelect: (Wallet) -> Void
    let onFailed: ((Wallet, AdapterState) -> Void)?

    var body: some View {
        let itemState = viewModel.itemState(searchText: searchText, blockchainFilter: blockchainFilter)

        let showFilter: Bool
        if case .noTokens = itemState {
            showFilter = false
        } else {
            showFilter = true
        }

        return VStack(spacing: 0) {
            if showFilter, let filter = blockchainFilter {
                let blockchains = viewModel.availableBlockchains
                FolderTabHeaderView(
                    tabs: [FolderTabHeaderView.Tab(title: "filter.all".localized, accessibilityIdentifier: TestTags.walletPickerTab("all"))]
                        + blockchains.map { FolderTabHeaderView.Tab(title: $0.name, accessibilityIdentifier: TestTags.walletPickerTab($0.uid)) },
                    currentTabIndex: Binding(
                        get: {
                            if let blockchain = filter.blockchain,
                               let index = blockchains.firstIndex(of: blockchain)
                            {
                                return index + 1
                            } else {
                                return 0
                            }
                        },
                        set: { index in
                            if index == 0 {
                                blockchainFilter = .all
                            } else {
                                blockchainFilter = .blockchain(blockchains[index - 1])
                            }
                        }
                    )
                )
            }

            if let filter = blockchainFilter {
                // each layer filters by its own chain, so the outgoing layer keeps its list during the switch; the
                // search field is in the navigation bar, outside the content, so the keyboard stays up on a switch
                FolderTabContentView(items: blockchainFilters, currentItem: filter, endsEditingOnSwitch: false) { layerFilter in
                    content(itemState: viewModel.itemState(searchText: searchText, blockchainFilter: layerFilter), showsTopDivider: false)
                }
            } else {
                content(itemState: itemState, showsTopDivider: true)
            }
        }
    }

    /// "All" followed by the chains in the order of the tabs
    private var blockchainFilters: [SendTokenListViewModel.BlockchainFilter] {
        [.all] + viewModel.availableBlockchains.map { .blockchain($0) }
    }

    @ViewBuilder private func content(itemState: SendTokenListViewModel.ItemState, showsTopDivider: Bool) -> some View {
        switch itemState {
        case .loading:
            VStack { LoaderIcon() }.frame(maxHeight: .infinity)
        case .noTokens:
            PlaceholderViewNew(icon: "wallet_in", subtitle: "balance.no_tokens".localized)
        case .empty:
            PlaceholderViewNew(icon: "warning_filled", subtitle: "alert.not_founded".localized)
        case let .loaded(items):
            ThemeList(items, showsTopDivider: showsTopDivider) { item in
                WalletListItemView(
                    item: item,
                    balancePrimaryValue: viewModel.balancePrimaryValue,
                    balanceHidden: viewModel.balanceHidden,
                    amountRounding: viewModel.amountRounding,
                    subtitleMode: .coinName,
                    isReachable: viewModel.isReachable
                ) {
                    onSelect(item.wallet)
                } failedAction: {
                    onFailed?(item.wallet, item.state)
                }
            }
        }
    }
}
