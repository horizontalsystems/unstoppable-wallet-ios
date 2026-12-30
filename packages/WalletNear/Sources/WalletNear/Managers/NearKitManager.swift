import Combine
import Foundation
import MarketKit
import NearKit
import WalletCore

class NearKitManager {
    private let restoreStateManager: RestoreStateManager
    private let restoreSettingsManager: RestoreSettingsManager
    private let marketKit: MarketKit.Kit
    private let walletManager: WalletManager
    private let nodeManager: NearNodeManager
    private let testNetManager: TestNetManager
    private let fastNearApiKey: String?
    private let autoEnableTokensOnReceive: Bool
    private let signingKeyProvider: (Account, KeyRef) throws -> SigningKey

    private var ftBalancesCancellable: AnyCancellable?
    private var cancellables = Set<AnyCancellable>()

    private weak var _nearKit: NearKit.Kit?
    private var currentAccount: Account?
    private var currentAccountId: String?
    private var watchedContractIds = Set<String>()

    private let queue: DispatchQueue
    private let kitStoppedSubject = PassthroughSubject<Void, Never>()

    init(
        restoreStateManager: RestoreStateManager, restoreSettingsManager: RestoreSettingsManager, marketKit: MarketKit.Kit, walletManager: WalletManager,
        nodeManager: NearNodeManager, testNetManager: TestNetManager, appLabel: String, fastNearApiKey: String?, autoEnableTokensOnReceive: Bool,
        signingKeyProvider: @escaping (Account, KeyRef) throws -> SigningKey
    ) {
        self.restoreStateManager = restoreStateManager
        self.restoreSettingsManager = restoreSettingsManager
        self.marketKit = marketKit
        self.walletManager = walletManager
        self.nodeManager = nodeManager
        self.testNetManager = testNetManager
        self.fastNearApiKey = fastNearApiKey
        self.autoEnableTokensOnReceive = autoEnableTokensOnReceive
        self.signingKeyProvider = signingKeyProvider
        queue = DispatchQueue(label: "\(appLabel).near-kit-manager", qos: .userInitiated)

        nodeManager.nodeUpdatedPublisher
            .receive(on: DispatchQueue.global(qos: .userInitiated))
            .sink { [weak self] _ in
                self?.dropKit()
            }
            .store(in: &cancellables)

        testNetManager.$testNetEnabled
            .receive(on: DispatchQueue.global(qos: .userInitiated))
            .sink { [weak self] _ in
                self?.dropKit()
            }
            .store(in: &cancellables)
    }

    private func dropKit() {
        queue.async { [weak self] in
            guard let self else { return }

            _nearKit = nil
            currentAccount = nil
            currentAccountId = nil
            watchedContractIds = []
            ftBalancesCancellable?.cancel()
            ftBalancesCancellable = nil
            kitStoppedSubject.send()
        }
    }

    private func _nearKit(account: Account) throws -> NearKit.Kit {
        let accountId = try address(account: account)

        if let _nearKit, let currentAccount, currentAccount == account, currentAccountId == accountId {
            return _nearKit
        }

        // the same wallet now opens another of its phrase's accounts: the old kit must stop syncing
        if let _nearKit, currentAccount == account {
            _nearKit.stop()
        }

        let network = network

        let kit = try NearKit.Kit.instance(
            accountId: accountId,
            network: network,
            rpcUrls: nodeManager.rpcUrls(network: network),
            fastNearApiKey: fastNearApiKey,
            walletId: account.id,
            minLogLevel: .error
        )

        kit.start()

        _nearKit = kit
        currentAccount = account
        currentAccountId = accountId
        watchedContractIds = []

        subscribe(nearKit: kit, account: account)

        return kit
    }

    private func subscribe(nearKit: NearKit.Kit, account: Account) {
        ftBalancesCancellable = nearKit.ftBalancesPublisher
            .receive(on: DispatchQueue.global(qos: .userInitiated))
            .sink { [weak self, restoreStateManager] ftBalances in
                let restoreState = restoreStateManager.restoreState(account: account, blockchainType: .near)

                restoreStateManager.setInitialRestored(account: account, blockchainType: .near)

                if !restoreState.initialRestored, !restoreState.shouldRestore, !account.watchAccount {
                    return
                }

                self?.handle(ftBalances: ftBalances, account: account)
            }
    }

    /// the index lists every token the account ever touched, so only tokens known to the coin list are enabled
    private func handle(ftBalances: [FtBalance], account: Account) {
        guard autoEnableTokensOnReceive else {
            return
        }

        let existingTokenTypeIds = walletManager.activeWallets.map(\.token.type.id)
        let queries = ftBalances
            .filter { $0.balance > 0 }
            .map { TokenQuery(blockchainType: .near, tokenType: .nep141(contractId: $0.contractId)) }
            .filter { !existingTokenTypeIds.contains($0.tokenType.id) }

        guard !queries.isEmpty, let tokens = try? marketKit.tokens(queries: queries), !tokens.isEmpty else {
            return
        }

        let enabledWallets = tokens.map { token in
            EnabledWallet(tokenQueryId: token.tokenQuery.id, accountId: account.id)
        }

        walletManager.save(enabledWallets: enabledWallets)
    }
}

extension NearKitManager {
    var network: NearKit.Network {
        testNetManager.testNetEnabled ? .testNet : .mainNet
    }

    static var network: NearKit.Network {
        NearPlugin.shared.kitManager.network
    }

    var nearKit: NearKit.Kit? {
        queue.sync { _nearKit }
    }

    func nearKit(account: Account) throws -> NearKit.Kit {
        try queue.sync { try _nearKit(account: account) }
    }

    var kitStoppedPublisher: AnyPublisher<Void, Never> {
        kitStoppedSubject.eraseToAnyPublisher()
    }

    /// an adapter of a dropped kit may stop after the new kit started; it must not touch the new kit's set
    func watch(contractId: String, nearKit: NearKit.Kit) {
        queue.async { [weak self] in
            guard let self, let _nearKit, _nearKit === nearKit else { return }

            watchedContractIds.insert(contractId)
            nearKit.watchTokens(contractIds: watchedContractIds)
        }
    }

    func unwatch(contractId: String, nearKit: NearKit.Kit) {
        queue.async { [weak self] in
            guard let self, let _nearKit, _nearKit === nearKit else { return }

            watchedContractIds.remove(contractId)
            nearKit.watchTokens(contractIds: watchedContractIds)
        }
    }
}

extension NearKitManager {
    /// The key the account signs with and its stored public key. Throws for an account that cannot sign on NEAR, and when
    /// the public key is not stored yet.
    func signingKey(account: Account) throws -> SigningKey {
        guard let key = NearKeyRefs.key(accountType: account.type) else {
            throw AdapterError.unsupportedAccount
        }

        return try signingKeyProvider(account, key)
    }

    /// The account the wallet opens: for a restored phrase the one chosen on restore (mainnet only),
    /// otherwise the implicit account of the stored public key; for a watch account its address. The secret is not read.
    func address(account: Account) throws -> String {
        if case let .nearAddress(address) = account.type {
            return address
        }

        if case .mnemonic = account.type, network == .mainNet,
           let chosen = restoreSettingsManager.settings(accountId: account.id, blockchainType: .near).nearAccountId
        {
            return chosen
        }

        return try NearKit.Signer.address(publicKey: signingKey(account: account).publicKey)
    }

    func signer(account: Account) throws -> NearSignerAdapter {
        try NearSignerAdapter(signingKey: signingKey(account: account), purpose: .transaction)
    }
}
