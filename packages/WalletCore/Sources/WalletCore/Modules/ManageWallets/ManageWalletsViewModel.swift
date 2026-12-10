import Combine
import Foundation
import MarketKit

/// All state is read and written on the main actor. The token fetch, a MarketKit database query, runs on a background
/// queue from a snapshot of the inputs taken on main, and its result is applied on main only if no later reload has
/// started since, so a slow result for an older filter never replaces a newer one.
@MainActor
class ManageWalletsViewModel: ObservableObject {
    private let account: Account
    private let walletManager = Core.shared.walletManager
    private let restoreSettingsService: RestoreSettingsService

    private let tokenFetcher = ManageWalletsTokenFetcher()
    private let tokenInfoProvider: ManageWalletsTokenInfoProvider
    private let fetchQueue = DispatchQueue(label: "\(AppConfig.label).manage_wallets", qos: .userInitiated)

    private var tokens = [Token]()
    private var tokensBlockchainFilter: Blockchain?
    private var tokensRequestId = 0
    private var wallets = Set<Wallet>()
    private var cancellables = Set<AnyCancellable>()

    /// The list and the chain filter it was built for, published together
    @Published private(set) var itemList = ItemList(blockchainFilter: nil, items: [])

    @Published var filter = ""

    let blockchains: [Blockchain]
    let canAddToken: Bool
    @Published var blockchainFilter: Blockchain? = nil {
        didSet {
            guard blockchainFilter != oldValue else {
                return
            }

            reloadTokens()
        }
    }

    init(account: Account, restoreSettingsService: RestoreSettingsService) {
        self.account = account
        self.restoreSettingsService = restoreSettingsService
        canAddToken = !AddTokenModule.items(account: account).isEmpty
        tokenInfoProvider = ManageWalletsTokenInfoProvider(restoreSettingsService: restoreSettingsService)

        wallets = Set(walletManager.activeWallets)

        let supported = (try? Core.shared.marketKit.blockchains(uids: BlockchainType.supported.map(\.uid))) ?? []

        blockchains = supported.sorted(by: { $0.type.order < $1.type.order })
        setupBindings()
        reloadTokens(initial: true)
    }

    private func setupBindings() {
        $filter
            .debounce(for: .milliseconds(300), scheduler: DispatchQueue.main)
            .removeDuplicates()
            .sink { [weak self] _ in
                self?.reloadTokens()
            }
            .store(in: &cancellables)

        walletManager.activeWalletDataUpdatedPublisher
            .receive(on: DispatchQueue.main)
            .sink { [weak self] walletData in
                self?.handleWalletsUpdated(walletData.wallets)
            }
            .store(in: &cancellables)

        restoreSettingsService.approveSettingsPublisher
            .receive(on: DispatchQueue.main)
            .sink { [weak self] tokenWithSettings in
                self?.handleApproveRestoreSettings(token: tokenWithSettings.token, settings: tokenWithSettings.settings)
            }
            .store(in: &cancellables)

        restoreSettingsService.rejectApproveSettingsPublisher
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in
                self?.reloadItems()
            }
            .store(in: &cancellables)
    }

    /// The first load runs synchronously, so the screen opens with its list; later loads fetch in the background.
    private func reloadTokens(initial: Bool = false) {
        tokensRequestId += 1

        let requestId = tokensRequestId
        let filter = filter
        let blockchainFilter = blockchainFilter
        let enabledTokens = wallets.map(\.token)
        let account = account
        let tokenFetcher = tokenFetcher

        if initial {
            let tokens = Self.fetchTokens(tokenFetcher: tokenFetcher, filter: filter, account: account, enabledTokens: enabledTokens, blockchainFilter: blockchainFilter)
            apply(tokens: tokens, blockchainFilter: blockchainFilter)
            return
        }

        fetchQueue.async { [weak self] in
            let tokens = ManageWalletsViewModel.fetchTokens(tokenFetcher: tokenFetcher, filter: filter, account: account, enabledTokens: enabledTokens, blockchainFilter: blockchainFilter)

            DispatchQueue.main.async {
                // a reload started after this one makes its result stale
                guard let self, requestId == self.tokensRequestId else {
                    return
                }

                self.apply(tokens: tokens, blockchainFilter: blockchainFilter)
            }
        }
    }

    private nonisolated static func fetchTokens(tokenFetcher: ManageWalletsTokenFetcher, filter: String, account: Account, enabledTokens: [Token], blockchainFilter: Blockchain?) -> [Token] {
        let fetched = tokenFetcher.fetch(
            filter: filter,
            account: account,
            preferredTokens: enabledTokens,
            allowedBlockchainTypes: blockchainFilter.map { [$0.type] }
        )

        let context = TokenSortContext()
        context.filter = filter
        context.enabledTokens = Set(enabledTokens)

        let criteria = filter.isEmpty
            ? SortCriterion.tokenByBlockchain
            : SortCriterion.tokenFilteredByBlockchain

        return fetched.sorted(by: criteria, context: context)
    }

    private func apply(tokens: [Token], blockchainFilter: Blockchain?) {
        self.tokens = tokens
        tokensBlockchainFilter = blockchainFilter
        reloadItems()
    }

    private func reloadItems() {
        itemList = ItemList(blockchainFilter: tokensBlockchainFilter, items: tokens.map { item(token: $0) })
    }

    private func item(token: Token) -> Item {
        let isEnabled = wallets.contains { $0.token == token }

        return Item(
            token: token,
            hasInfo: tokenInfoProvider.hasInfo(token: token, isEnabled: isEnabled),
            isEnabled: isEnabled
        )
    }

    private func handleWalletsUpdated(_ newWallets: [Wallet]) {
        wallets = Set(newWallets)
        reloadItems()
    }

    private func handleApproveRestoreSettings(token: Token, settings: RestoreSettings) {
        if !settings.isEmpty {
            restoreSettingsService.save(settings: settings, account: account, blockchainType: token.blockchainType)
        }

        saveWallet(for: token)
    }

    private func saveWallet(for token: Token) {
        let wallet = Wallet(token: token, account: account)
        walletManager.save(wallets: [wallet])
    }
}

extension ManageWalletsViewModel {
    var blockchainFilterIndex: Int {
        guard let blockchainFilter, let index = blockchains.firstIndex(of: blockchainFilter) else { // all
            return 0
        }

        return index + 1
    }

    func setBlockchainFilter(index: Int) {
        if index <= 0 {
            blockchainFilter = nil
        } else {
            blockchainFilter = blockchains[index - 1]
        }
    }

    func toggle(item: Item, enabled: Bool) {
        if enabled {
            enable(token: item.token)
        } else {
            disable(token: item.token)
        }
    }

    func showInfo(item: Item) -> ManageWalletsTokenInfoProvider.InfoItem? {
        guard let infoItem = tokenInfoProvider.infoItem(token: item.token, accountId: account.id) else {
            return nil
        }

        stat(page: .coinManager, event: .openTokenInfo(token: item.token))

        return infoItem
    }

    private func enable(token: Token) {
        // settings are asked once per chain: a token of a chain already running uses that chain's settings
        let chainEnabled = wallets.contains { $0.token.blockchainType == token.blockchainType }

        if !token.blockchainType.restoreSettingTypes.isEmpty, !chainEnabled {
            restoreSettingsService.approveSettings(token: token, account: account)
        } else {
            saveWallet(for: token)
            stat(page: .coinManager, event: .enableToken(token: token))
        }
    }

    private func disable(token: Token) {
        let walletsToDelete = wallets.filter { $0.token == token }
        walletManager.delete(wallets: Array(walletsToDelete))
        stat(page: .coinManager, event: .disableToken(token: token))
    }
}

extension ManageWalletsViewModel {
    struct Item: Identifiable, Equatable, Hashable {
        let token: Token
        let hasInfo: Bool
        let isEnabled: Bool

        var id: Int {
            token.hashValue
        }

        static func == (lhs: Item, rhs: Item) -> Bool {
            lhs.id == rhs.id && lhs.hasInfo == rhs.hasInfo && lhs.isEnabled == rhs.isEnabled
        }

        func hash(into hasher: inout Hasher) {
            hasher.combine(id)
            hasher.combine(hasInfo)
            hasher.combine(isEnabled)
        }
    }

    /// A list of items with the chain filter it was built for, `nil` being "All"
    struct ItemList: Equatable {
        let blockchainFilter: Blockchain?
        let items: [Item]
    }
}
