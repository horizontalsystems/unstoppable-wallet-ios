import MarketKit
import SwiftUI

struct ManageWalletsView: View {
    @StateObject var viewModel: ManageWalletsViewModel

    @State private var path = NavigationPath()
    @Binding var isPresented: Bool

    private let restoreSettingsView: RestoreSettingsView

    init(account: Account, isPresented: Binding<Bool>) {
        let (service, restoreSettingsView) = RestoreSettingsModule.module(statPage: .coinManager)
        self.restoreSettingsView = restoreSettingsView
        _viewModel = .init(wrappedValue: ManageWalletsViewModel(account: account, restoreSettingsService: service))

        _isPresented = isPresented
    }

    var body: some View {
        ThemeNavigationStack(path: $path) {
            ThemeView(style: .list) {
                VStack(spacing: 0) {
                    FolderTabHeaderView(
                        tabs: [FolderTabHeaderView.Tab(title: "filter.all".localized, accessibilityIdentifier: TestTags.manageCoinsTab("all"))]
                            + viewModel.blockchains.map { FolderTabHeaderView.Tab(title: $0.name, accessibilityIdentifier: TestTags.manageCoinsTab($0.uid)) },
                        currentTabIndex: Binding(
                            get: {
                                viewModel.blockchainFilterIndex
                            },
                            set: { index in
                                viewModel.setBlockchainFilter(index: index)
                            }
                        )
                    )

                    // the search field is in the navigation bar, outside the content, so the keyboard stays up on a switch
                    FolderTabContentView(items: blockchainFilters, currentItem: viewModel.blockchainFilter, endsEditingOnSwitch: false) { blockchain in
                        FilterContentView(viewModel: viewModel, blockchain: blockchain)
                    }
                }
            }
            .navigationTitle("manage_wallets.title".localized)
            .searchBar(text: $viewModel.filter, prompt: "placeholder.search".localized)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(action: {
                        isPresented = false
                    }) {
                        Image("close")
                    }
                }

                if viewModel.canAddToken {
                    ToolbarItem(placement: .primaryAction) {
                        Button(action: {
                            openAddToken()
                        }) {
                            Image("plus")
                        }
                        .modifier(ConfirmationButtonStyle())
                        .accessibilityIdentifier(TestTags.manageCoinsAddToken)
                    }
                }
            }
        }
    }

    /// `nil` is the "All" filter, followed by the chains in the order of the tabs
    private var blockchainFilters: [Blockchain?] {
        [nil] + viewModel.blockchains
    }

    private func openAddToken() {
        guard let (account, items) = AddTokenModule.items() else {
            return
        }

        let viewModel = AddTokenViewModel(account: account, items: items, coinManager: Core.shared.coinManager, walletManager: Core.shared.walletManager)

        Coordinator.shared.present { isPresented in
            AddTokenView(viewModel: viewModel, isPresented: isPresented)
        }

        stat(page: .coinManager, event: .open(page: .addToken))
    }
}

extension ManageWalletsView {
    /// The list for one chain filter. The view model publishes each list tagged with the filter it was built for, and
    /// publishes the list of a newly selected filter asynchronously, so each layer shows the published list only while
    /// it is tagged with the layer's own filter and otherwise the list it last had: the outgoing layer of a switch goes on
    /// showing its own chain's list, and a layer brought back during a switch does not show the list of another chain.
    private struct FilterContentView: View {
        @ObservedObject var viewModel: ManageWalletsViewModel
        let blockchain: Blockchain?

        /// `nil` until the layer has had a list of its own filter
        @State private var lastItems: [ManageWalletsViewModel.Item]?

        init(viewModel: ManageWalletsViewModel, blockchain: Blockchain?) {
            _viewModel = ObservedObject(wrappedValue: viewModel)
            self.blockchain = blockchain
            _lastItems = State(initialValue: Self.ownItems(itemList: viewModel.itemList, blockchain: blockchain))
        }

        private static func ownItems(itemList: ManageWalletsViewModel.ItemList, blockchain: Blockchain?) -> [ManageWalletsViewModel.Item]? {
            itemList.blockchainFilter == blockchain ? itemList.items : nil
        }

        private var isCurrent: Bool {
            blockchain == viewModel.blockchainFilter
        }

        private var items: [ManageWalletsViewModel.Item]? {
            Self.ownItems(itemList: viewModel.itemList, blockchain: blockchain) ?? lastItems
        }

        var body: some View {
            Group {
                if let items, !viewModel.filter.isEmpty, items.isEmpty {
                    PlaceholderViewNew(icon: "warning_filled", subtitle: "manage_wallets.not_found".localized)
                } else {
                    ManageWalletListView(viewModel: viewModel, items: items ?? [], isCurrent: isCurrent)
                }
            }
            .onChange(of: viewModel.itemList) { _, itemList in
                if let items = Self.ownItems(itemList: itemList, blockchain: blockchain) {
                    lastItems = items
                }
            }
        }
    }
}
