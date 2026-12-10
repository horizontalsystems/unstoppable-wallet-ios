import SwiftUI

struct MarketTabView: View {
    @StateObject var viewModel = MarketTabViewModel()

    @StateObject var watchlistViewModel = WatchlistViewModel(page: .markets, section: .coins)
    @StateObject var coinsViewModel = MarketCoinsViewModel()
    @StateObject var marketWatchlistViewModel = MarketWatchlistViewModel()

    @State private var loadedTabs = [MarketModule.Tab]()

    var body: some View {
        VStack(spacing: 0) {
            FolderTabHeaderView(items: MarketModule.Tab.allCases, currentItem: $viewModel.currentTab) {
                FolderTabHeaderView.Tab(title: $0.title, accessibilityIdentifier: TestTags.marketTab($0.rawValue))
            }

            FolderTabContentView(items: MarketModule.Tab.allCases, currentItem: viewModel.currentTab) { tab in
                switch tab {
                case .coins: MarketCoinsView(viewModel: coinsViewModel, watchlistViewModel: watchlistViewModel)
                case .watchlist: MarketWatchlistView(viewModel: marketWatchlistViewModel)
                }
            }
            .onChange(of: viewModel.currentTab) { tab in
                stat(page: .markets, event: .switchTab(tab: tab.statTab))
                load(tab: tab)
            }
            .onFirstAppear {
                load(tab: viewModel.currentTab)
            }
        }
    }

    private func load(tab: MarketModule.Tab) {
        guard !loadedTabs.contains(tab) else {
            return
        }

        loadedTabs.append(tab)

        switch tab {
        case .coins: coinsViewModel.load()
        case .watchlist: marketWatchlistViewModel.load()
        }
    }
}
