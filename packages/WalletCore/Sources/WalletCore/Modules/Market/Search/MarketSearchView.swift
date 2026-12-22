import Kingfisher
import MarketKit
import SwiftUI

struct MarketSearchView: View {
    @StateObject var viewModel = MarketSearchViewModel()
    @StateObject var watchlistViewModel = WatchlistViewModel(page: .marketSearch)

    @Binding var isPresented: Bool
    @State private var path = NavigationPath()
    @State private var advancedSearchPresented = false

    var body: some View {
        ThemeNavigationStack(path: $path) {
            ThemeView(style: .list) {
                switch viewModel.state {
                case let .placeholder(recentFullCoins, popularFullCoins):
                    ThemeList {
                        if !recentFullCoins.isEmpty {
                            Section {
                                ListForEach(recentFullCoins) { fullCoin in
                                    itemContent(fullCoin: fullCoin, identifier: TestTags.marketSearchRecent(fullCoin.coin.uid))
                                }
                            } header: {
                                ThemeListSectionHeader(text: "market.search.recent".localized)
                            }
                        }

                        Section {
                            ListForEach(popularFullCoins) { fullCoin in
                                itemContent(fullCoin: fullCoin, identifier: TestTags.marketSearchPopular(fullCoin.coin.uid))
                            }
                        } header: {
                            ThemeListSectionHeader(text: "market.search.popular".localized)
                        }
                    }
                case let .searchResults(fullCoins):
                    if fullCoins.isEmpty {
                        PlaceholderViewNew(icon: "warning_filled", subtitle: "alert.not_founded".localized)
                    } else {
                        ThemeList {
                            ListForEach(fullCoins) { fullCoin in
                                itemContent(fullCoin: fullCoin, identifier: TestTags.marketSearchCoin(fullCoin.coin.uid))
                            }
                        }
                    }
                }
            }
            .navigationTitle("market.search.title".localized)
            .searchBar(text: $viewModel.searchText, prompt: "placeholder.search".localized, autoFocus: true)
            .navigationDestination(isPresented: $advancedSearchPresented) {
                MarketAdvancedSearchView(isParentPresented: $isPresented)
            }
            .toolbar {
                ToolbarItem(placement: .primaryAction) {
                    Button(action: {
                        advancedSearchPresented = true
                    }) {
                        Image("manage")
                    }
                    .accessibilityIdentifier(TestTags.marketSearchFilters)
                }

                ToolbarItem(placement: .cancellationAction) {
                    Button(action: {
                        isPresented = false
                    }) {
                        Image("close")
                    }
                }
            }
        }
    }

    @ViewBuilder private func itemContent(fullCoin: FullCoin, identifier: String) -> some View {
        let coin = fullCoin.coin

        Cell(
            left: { CoinIconView(coin: coin) },
            middle: { MultiText(title: coin.code, subtitle: coin.name) },
            right: {
                WatchlistView.watchButton(viewModel: watchlistViewModel, coinUid: coin.uid)
                    .contentShape(Rectangle())
                    .onTapGesture {}
            },
            action: {
                // The search field stays first responder under the presented coin page and
                // iOS restores its keyboard on return: resign before presenting.
                UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil)
                viewModel.handleOpen(coinUid: coin.uid)
                Coordinator.shared.presentCoinPage(coin: coin, page: .marketSearch)
            }
        )
        .accessibilityIdentifier(identifier)
    }
}
