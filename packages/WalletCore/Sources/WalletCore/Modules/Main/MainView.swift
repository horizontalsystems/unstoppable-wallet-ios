import SwiftUI

struct MainView: View {
    @StateObject var viewModel = MainViewModel()
    @StateObject var badgeViewModel = MainBadgeViewModel()
    @StateObject var walletViewModel = WalletViewModel()
    @StateObject var multiSwapViewModel = MultiSwapViewModel()
    @StateObject var splitSwapViewModel = SplitSwapViewModel()
    @StateObject var crossPayViewModel = CrossPayViewModel()

    @State private var selectedWallet: Wallet?
    @State private var swapSendPresented = false
    @State private var splitRecipientsPresented = false
    @State private var splitSendPresented = false
    @State private var crossPayConfirmation: CrossPayConfirmation?
    @State private var walletConnectPresented = false

    @State private var backupAccount: Account?

    var body: some View {
        ThemeNavigationStack {
            ZStack {
                TabView(selection: $viewModel.selectedTab) {
                    if viewModel.showMarket {
                        MarketView()
                            .tabItem { Label("", image: "market_filled").accessibilityIdentifier(TestTags.tab("Market")) }
                            .tag(MainViewModel.Tab.markets)
                            .tint(.themeLeah)
                    }

                    WalletView(viewModel: walletViewModel, selectedWallet: $selectedWallet)
                        .tabItem { Label("", image: "wallet_filled").accessibilityIdentifier(TestTags.tab("Balance")) }
                        .tag(MainViewModel.Tab.wallet)
                        .tint(.themeLeah)

                    if viewModel.showSwap {
                        MultiSwapView(
                            viewModel: multiSwapViewModel,
                            splitViewModel: splitSwapViewModel,
                            crossPayViewModel: crossPayViewModel,
                            sendPresented: $swapSendPresented,
                            splitRecipientsPresented: $splitRecipientsPresented,
                            crossPayConfirmation: $crossPayConfirmation
                        )
                        .tabItem { Label("", image: "swap_filled").accessibilityIdentifier(TestTags.tab("Swap")) }
                        .tag(MainViewModel.Tab.swap)
                        .tint(.themeLeah)
                    }

                    MainSettingsView(walletConnectPresented: $walletConnectPresented)
                        .tabItem { Label("", image: "settings_filled").accessibilityIdentifier(TestTags.tab("Settings")) }
                        .tag(MainViewModel.Tab.settings)
                        .badge(badgeViewModel.badge.map { _ in "1" })
                        .tint(.themeLeah)
                }
                .tint(.themeBrand)
            }
            .navigationDestination(item: $selectedWallet) { wallet in
                WalletTokenModule.view(wallet: wallet)
            }
            .navigationDestination(isPresented: $swapSendPresented) {
                MultiSwapSendDestinationView(viewModel: multiSwapViewModel) {
                    multiSwapViewModel.reset()
                    swapSendPresented = false
                }
            }
            .navigationDestination(item: $crossPayConfirmation) { confirmation in
                CrossPaySendDestinationView(confirmation: confirmation) {
                    // popped first: the destination holds its own snapshot, so the reset never shows under it
                    crossPayConfirmation = nil
                    crossPayViewModel.reset()
                }
            }
            .onReceive(crossPayViewModel.accountChangedSubject) {
                // a confirmation made for the previous account is not sent from the new one
                crossPayConfirmation = nil
            }
            .navigationDestination(isPresented: $splitRecipientsPresented) {
                SplitSwapRecipientsView(viewModel: splitSwapViewModel) {
                    splitSendPresented = true
                }
                .navigationDestination(isPresented: $splitSendPresented) {
                    SplitSwapSendDestinationView(viewModel: splitSwapViewModel) {
                        splitSwapViewModel.reset()
                        splitSendPresented = false
                        splitRecipientsPresented = false
                    }
                }
            }
            .navigationDestination(isPresented: $walletConnectPresented) {
                WCSessionsView()
                    .onFirstAppear {
                        stat(page: .settings, event: .open(page: .walletConnect))
                    }
            }
            .navigationTitle(title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbarRole(toolbarRole)
            .toolbar { toolbar() }
        }
    }

    @ToolbarContentBuilder func toolbar() -> some ToolbarContent {
        switch viewModel.selectedTab {
        case .markets:
            ToolbarItem(placement: .primaryAction) {
                Button(action: {
                    Coordinator.shared.present { isPresented in
                        MarketSearchView(isPresented: isPresented)
                    }
                    stat(page: .markets, event: .open(page: .marketSearch))
                }) {
                    Image("search")
                }
                .accessibilityIdentifier(TestTags.marketSearch)
            }
        case .wallet:
            if let account = walletViewModel.account {
                // a watch account has no scan button on the balance either — it cannot spend what it scans
                if walletViewModel.buttonHidden, !account.watchAccount {
                    ToolbarItemGroup(placement: .primaryAction) {
                        Button(action: onTapScan) {
                            Image("scan")
                        }
                    }

                    if #available(iOS 26, *) {
                        ToolbarSpacer(.fixed, placement: .primaryAction)
                    }
                }

                ToolbarItemGroup(placement: .primaryAction) {
                    Button(action: onTapHistory) {
                        Image("clock")
                    }
                    .accessibilityIdentifier(TestTags.balanceTransactions)
                }

                if #available(iOS 26, *) {
                    ToolbarSpacer(.fixed, placement: .primaryAction)
                }

                ToolbarItemGroup(placement: .primaryAction) {
                    Button(action: {
                        Coordinator.shared.present { isPresented in
                            ManageAccountsView(parentPresented: isPresented)
                        }
                        stat(page: .balance, event: .open(page: .manageWallets))
                    }) {
                        Image("wallet_change")
                    }
                    .accessibilityIdentifier(TestTags.balanceManageAccounts)
                }
            }
        case .swap, .transactions, .settings:
            ToolbarItem {}
        }
    }

    private func onTapScan() {
        Coordinator.shared.present { isPresented in
            ScanQrView(reportAfterDismiss: true, isPresented: isPresented) { text in
                walletViewModel.process(scanned: text)
            }
            .ignoresSafeArea()
        }
        stat(page: .balance, event: .open(page: .scanQrCode))
    }

    private func onTapHistory() {
        Coordinator.shared.present { isPresented in
            MainActivityView(isPresented: isPresented)
        }
        stat(page: .transactions, event: .open(page: .transactions))
    }

    var title: String {
        switch viewModel.selectedTab {
        case .markets:
            return "market.title".localized
        case .wallet:
            return walletViewModel.account?.name ?? "balance.title".localized
        case .swap:
            return "swap.title".localized
        case .transactions:
            return "transactions.title".localized
        case .settings:
            return "settings.title".localized
        }
    }

    private var toolbarRole: ToolbarRole {
        // `.editor` leading-aligns the account name; the no-wallet state keeps its title centred.
        viewModel.selectedTab == .wallet && walletViewModel.account != nil ? .editor : .automatic
    }
}

extension MainView {
    struct BadgeView: View {
        private let emptyBadgeSize: CGFloat = 10
        @State private var textHeight: CGFloat = 0

        let badge: String

        var body: some View {
            if badge.isEmpty {
                Circle()
                    .foregroundStyle(Color.themeRed)
                    .frame(width: emptyBadgeSize, height: emptyBadgeSize)
            } else {
                Text(badge)
                    .font(.themeMicro)
                    .foregroundStyle(Color.white)
                    .padding(.horizontal, 2)
                    .padding(.vertical, 2)
                    .frame(minWidth: textHeight)
                    .background(
                        GeometryReader { geometry in
                            Color.themeRed
                                .onAppear {
                                    textHeight = geometry.size.height
                                }
                        }
                    )
                    .clipShape(Capsule())
            }
        }
    }
}

struct AccountsLostView: View {
    let records: [AccountRecord]
    @Binding var isPresented: Bool

    var body: some View {
        BottomSheetView(
            items: [
                .title(icon: ThemeImage.warning, title: "lost_accounts.warning_title".localized),
                .text(text: "lost_accounts.warning_message".localized(records.map { "- \($0.name)" }.joined(separator: "\n"))),
                .buttonGroup(.init(buttons: [
                    .init(style: .primary, title: "button.i_understand".localized) {
                        isPresented = false
                    },
                ])),
            ]
        )
    }
}

struct ToolbarBadgeModifier: ViewModifier {
    let visible: Bool

    func body(content: Content) -> some View {
        content
            .overlay(alignment: .topTrailing) {
                if visible {
                    Circle()
                        .fill(Color.red)
                        .frame(width: 8, height: 8)
                        .offset(x: 3, y: -3)
                }
            }
    }
}
