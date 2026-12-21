import Combine
import Foundation
import MarketKit
import RxSwift

public class WalletTokenViewModel: ObservableObject {
    private let coinPriceService = WalletCoinPriceService()
    private let walletService: WalletService
    private let cloudBackupManager = Core.shared.cloudBackupManager
    private let balanceHiddenManager = Core.shared.balanceHiddenManager
    private let appManager = Core.shared.appManager
    private let reachabilityManager = Core.shared.reachabilityManager
    private let appStateManager = AppStateManager.instance

    private let disposeBag = DisposeBag()
    private var cancellables = Set<AnyCancellable>()

    public let wallet: Wallet

    @Published public var balanceHidden: Bool
    @Published var isMainNet: Bool
    @Published public var balanceData: BalanceData
    @Published var state: AdapterState
    @Published var caution: CautionNew?
    @Published var priceItem: WalletCoinPriceService.Item?
    @Published private(set) var isReachable: Bool = true

    public init(wallet: Wallet) {
        self.wallet = wallet
        isReachable = reachabilityManager.isReachable
        walletService = WalletServiceFactory().walletService(account: wallet.account)

        balanceHidden = balanceHiddenManager.balanceHidden
        isMainNet = true
        balanceData = BalanceData(balance: 0)
        state = .syncing(progress: nil, remaining: nil, lastBlockDate: nil)
        priceItem = wallet.priceCoinUid.flatMap { coinPriceService.item(coinUid: $0) }

        // Set before the first read, so adapters created in between are not missed.
        walletService.delegate = self
        coinPriceService.delegate = self

        balanceData = walletService.balanceData(wallet: wallet)
            ?? Core.shared.enabledWalletCacheManager.cacheContainer(accountId: wallet.account.id).balanceData(wallet: wallet)
            ?? BalanceData(balance: 0)
        syncAdapterValues()

        coinPriceService.set(coinUids: Set([wallet.priceCoinUid].compactMap { $0 }))

        subscribe(disposeBag, appManager.willEnterForegroundObservable) { [weak self] in
            self?.coinPriceService.refresh()
        }

        balanceHiddenManager.balanceHiddenObservable
            .observeOn(MainScheduler.instance)
            .subscribe(onNext: { [weak self] in
                self?.balanceHidden = $0
            })
            .disposed(by: disposeBag)

        reachabilityManager.$isReachable
            .receive(on: DispatchQueue.main)
            .sink { [weak self] in self?.isReachable = $0 }
            .store(in: &cancellables)

        // `buttons` is computed off swapEnabled; re-render when the flag flips mid-session.
        appStateManager.$swapEnabled
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in self?.objectWillChange.send() }
            .store(in: &cancellables)
    }

    public func refresh() async {
        walletService.refresh()
        coinPriceService.refresh()

        try? await Task.sleep(seconds: 1)
    }
}

extension WalletTokenViewModel {
    /// Reads what the adapter has now. Without an adapter the current or cached balance is kept. Called on the main thread:
    /// the getters wait for the queue of `WalletAdapterService`, on which its callbacks run.
    private func syncAdapterValues() {
        isMainNet = walletService.isMainNet(wallet: wallet) ?? true
        state = walletService.state(wallet: wallet) ?? .syncing(progress: nil, remaining: nil, lastBlockDate: nil)
        caution = walletService.caution(wallet: wallet)

        if let balanceData = walletService.balanceData(wallet: wallet) {
            self.balanceData = balanceData
        }
    }
}

extension WalletTokenViewModel: IWalletServiceDelegate {
    func didUpdateWallets(walletService _: WalletService) {
        // Called on the queue of `WalletAdapterService` when its adapters change, also when one has been created after a failure.
        DispatchQueue.main.async { [weak self] in
            self?.syncAdapterValues()
        }
    }

    func didUpdate(wallets _: [Wallet], walletService _: WalletService) {
        // todo???
    }

    func didUpdate(isMainNet: Bool, wallet: Wallet) {
        guard wallet == self.wallet else {
            return
        }

        DispatchQueue.main.async {
            self.isMainNet = isMainNet
        }
    }

    func didUpdate(balanceData: BalanceData, wallet: Wallet) {
        guard wallet == self.wallet else {
            return
        }

        DispatchQueue.main.async {
            self.balanceData = balanceData
        }
    }

    func didUpdate(state: AdapterState, wallet: Wallet) {
        guard wallet == self.wallet else {
            return
        }

        DispatchQueue.main.async {
            self.state = state
        }
    }

    func didUpdate(caution: CautionNew?, wallet: Wallet) {
        guard wallet == self.wallet else {
            return
        }

        DispatchQueue.main.async {
            self.caution = caution
        }
    }
}

extension WalletTokenViewModel: IWalletCoinPriceServiceDelegate {
    func didUpdate(itemsMap: [String: WalletCoinPriceService.Item]?) {
        guard let priceCoinUid = wallet.priceCoinUid, let itemsMap, let priceItem = itemsMap[priceCoinUid] else {
            return
        }

        DispatchQueue.main.async {
            self.priceItem = priceItem
        }
    }
}

extension WalletTokenViewModel {
    var title: String {
        var title = wallet.coin.code
        if let badge = wallet.badge {
            title += " (\(badge))"
        }
        return title
    }

    var buttons: [WalletButton] {
        if wallet.account.watchAccount {
            return []
        }

        var buttons: [WalletButton] = [.chart, .receive, .send]

        if swapEnabled {
            buttons.append(.swap)
        }

        return buttons
    }

    var swapEnabled: Bool {
        appStateManager.swapEnabled
    }

    func onTapReceive() {
        Coordinator.shared.present { [wallet] isPresented in
            EmptyThemeNavigationStack { path in
                ReceiveAddressModule.instance(wallet: wallet, path: path, onDismiss: {
                    isPresented.wrappedValue = false
                })
            }
        }

        stat(page: .tokenPage, event: .openReceive(token: wallet.token))
    }

    func onTapAmount() {
        balanceHiddenManager.toggleBalanceHidden()
    }
}
