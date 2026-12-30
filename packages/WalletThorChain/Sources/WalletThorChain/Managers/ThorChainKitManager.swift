import BigInt
import Combine
import Foundation
import MarketKit
import RxRelay
import RxSwift
import ThorChainKit
import WalletCore

protocol IThorChainEndpointConfigurationProvider {
    func configuration() throws -> ThorChainEndpointConfiguration
}

struct ThorChainEndpointConfiguration {
    let value: ThorChainKit.EndpointConfiguration
    let approvedMainnetHosts: Set<String>
}

final class ThorChainEndpointConfigurationProvider: IThorChainEndpointConfigurationProvider {
    func configuration() throws -> ThorChainEndpointConfiguration {
        let families = try [
            ThorChainKit.EndpointFamilyDescriptor(
                id: "Rorcual",
                cosmosRestURL: URL(string: "https://api-thorchain.rorcual.xyz")!,
                cometBftURL: URL(string: "https://rpc-thorchain.rorcual.xyz")!
            ),
            ThorChainKit.EndpointFamilyDescriptor(
                id: "IBS",
                cosmosRestURL: URL(string: "https://thorchain.ibs.team/api")!,
                cometBftURL: URL(string: "https://thorchain.ibs.team/rpc")!
            ),
            ThorChainKit.EndpointFamilyDescriptor(
                id: "Keplr",
                cosmosRestURL: URL(string: "https://lcd-thorchain.keplr.app")!,
                cometBftURL: URL(string: "https://rpc-thorchain.keplr.app")!
            ),
            // The THORNode endpoint thorchain-kit-android ships as its default. Android
            // reaches it through `thorchain_api` only; this kit also verifies chain
            // identity and height over CometBFT, which the same host serves under
            // `thorchain_rpc`. Listed last, not first: it intermittently answers the
            // account read with HTTP 500, and 500 is not a retryable status.
            ThorChainKit.EndpointFamilyDescriptor(
                id: "Liquify",
                cosmosRestURL: URL(string: "https://gateway.liquify.com/chain/thorchain_api")!,
                cometBftURL: URL(string: "https://gateway.liquify.com/chain/thorchain_rpc")!
            ),
        ]
        return try ThorChainEndpointConfiguration(
            value: ThorChainKit.EndpointConfiguration(
                families: families,
                midgardURLs: [URL(string: "https://gateway.liquify.com/chain/thorchain_midgard/")!]
            ),
            approvedMainnetHosts: [
                "api-thorchain.rorcual.xyz",
                "rpc-thorchain.rorcual.xyz",
                "thorchain.ibs.team",
                "lcd-thorchain.keplr.app",
                "rpc-thorchain.keplr.app",
                "gateway.liquify.com",
            ]
        )
    }
}

/// Maya Protocol (mayanode, a thornode fork) served by the same kit; single public
/// node family so far, mirroring thorchain-kit-android's MayaMainnet defaults.
final class MayaChainEndpointConfigurationProvider: IThorChainEndpointConfigurationProvider {
    func configuration() throws -> ThorChainEndpointConfiguration {
        let families = try [
            ThorChainKit.EndpointFamilyDescriptor(
                id: "Mayanode",
                cosmosRestURL: URL(string: "https://mayanode.mayachain.info")!,
                cometBftURL: URL(string: "https://tendermint.mayachain.info")!
            ),
        ]
        return try ThorChainEndpointConfiguration(
            value: ThorChainKit.EndpointConfiguration(
                families: families,
                midgardURLs: [URL(string: "https://midgard.mayachain.info/")!]
            ),
            approvedMainnetHosts: [
                "mayanode.mayachain.info",
                "tendermint.mayachain.info",
                "midgard.mayachain.info",
            ]
        )
    }
}

final class ThorChainKitWrapper {
    let thorChainKit: ThorChainKit.Kit
    private let signer: (any ThorChainKit.ISigner)?

    init(thorChainKit: ThorChainKit.Kit, signer: (any ThorChainKit.ISigner)?) {
        self.thorChainKit = thorChainKit
        self.signer = signer
    }

    func quote(to recipient: ThorChainKit.Address, amount: ThorChainKit.SendAmount, memo: String?, denom: ThorChainKit.Denom) async throws -> ThorChainKit.SendQuote {
        try await thorChainKit.quote(to: recipient, amount: amount, memo: memo, denom: denom)
    }

    func bondQuote(node: ThorChainKit.Address, amount: BigUInt) async throws -> ThorChainKit.SendQuote {
        try await thorChainKit.bondQuote(node: node, amount: amount)
    }

    /// `amount` 0 returns the whole bond.
    func unbondQuote(node: ThorChainKit.Address, amount: BigUInt) async throws -> ThorChainKit.SendQuote {
        try await thorChainKit.unbondQuote(node: node, amount: amount)
    }

    /// False for a watch account.
    var canSign: Bool {
        signer != nil
    }

    func send(quote: ThorChainKit.SendQuote) async throws -> ThorChainKit.SendSubmission {
        guard let signer else {
            throw Error.signerNotSupported
        }

        return try await thorChainKit.send(quote: quote, signer: signer)
    }

    enum Error: Swift.Error {
        case signerNotSupported
    }
}

final class ThorChainKitManager {
    private let disposeBag = DisposeBag()
    private weak var _wrapper: ThorChainKitWrapper?
    private var currentIdentity: CacheIdentity?
    private let queue: DispatchQueue
    private let endpointManager: ThorChainEndpointManager
    private let network: ThorChainKit.Network
    // Auto-enable dependencies; nil leaves held-token auto-enable off (the Maya kit manager, tests)
    private let restoreStateManager: RestoreStateManager?
    private let marketKit: MarketKit.Kit?
    private let walletManager: WalletManager?
    private let autoEnableTokensOnReceive: Bool
    private let signingKeyProvider: (Account, KeyRef) throws -> SigningKey
    private let kitUpdatedRelay = PublishRelay<Void>()
    private var balanceCancellable: AnyCancellable?
    private var transactionsCancellable: AnyCancellable?

    init(endpointManager: ThorChainEndpointManager, appLabel: String, autoEnableTokensOnReceive: Bool = false, restoreStateManager: RestoreStateManager? = nil, marketKit: MarketKit.Kit? = nil, walletManager: WalletManager? = nil, network: ThorChainKit.Network = .mainnet, signingKeyProvider: @escaping (Account, KeyRef) throws -> SigningKey) {
        self.endpointManager = endpointManager
        self.autoEnableTokensOnReceive = autoEnableTokensOnReceive
        self.restoreStateManager = restoreStateManager
        self.marketKit = marketKit
        self.walletManager = walletManager
        self.network = network
        self.signingKeyProvider = signingKeyProvider
        queue = DispatchQueue(label: "\(appLabel).thor-chain-kit-manager.\(network.chain.rawValue)", qos: .userInitiated)

        endpointManager.endpointObservable
            .subscribeOn(ConcurrentDispatchQueueScheduler(qos: .userInitiated))
            .observeOn(ConcurrentDispatchQueueScheduler(qos: .userInitiated))
            .subscribe(onNext: { [weak self] in
                self?.handleUpdatedEndpoint()
            })
            .disposed(by: disposeBag)
    }

    convenience init(endpointProvider: IThorChainEndpointConfigurationProvider, appLabel: String, network: ThorChainKit.Network = .mainnet, signingKeyProvider: @escaping (Account, KeyRef) throws -> SigningKey) {
        self.init(
            endpointManager: ThorChainEndpointManager(endpointProvider: endpointProvider, blockchainType: network.chain == .maya ? .mayaChain : .thorChain),
            appLabel: appLabel,
            network: network,
            signingKeyProvider: signingKeyProvider
        )
    }

    private func handleUpdatedEndpoint() {
        let kitDropped = queue.sync {
            guard _wrapper != nil else { return false }

            _wrapper = nil
            currentIdentity = nil
            return true
        }

        // outside `queue`: the relay runs its subscribers synchronously on the calling thread
        if kitDropped {
            kitUpdatedRelay.accept(())
        }
    }

    var thorChainKitWrapper: ThorChainKitWrapper? {
        queue.sync { _wrapper }
    }

    var kitUpdatedObservable: Observable<Void> {
        kitUpdatedRelay.asObservable()
    }

    func thorChainKitWrapper(account: Account) throws -> ThorChainKitWrapper {
        try queue.sync {
            try _kitWrapper(account: account)
        }
    }

    private func _kitWrapper(account: Account) throws -> ThorChainKitWrapper {
        let address: ThorChainKit.Address
        let signer: ThorChainSignerAdapter?
        if let watchedAddress = try watchedAddress(account: account) {
            address = watchedAddress
            signer = nil
        } else {
            let signingKey = try signingKey(account: account)
            address = try self.address(signingKey: signingKey)
            signer = ThorChainSignerAdapter(signingKey: signingKey, purpose: .transaction)
        }

        let endpointConfiguration = try endpointManager.endpointConfiguration()
        try validate(endpointConfiguration: endpointConfiguration)

        let identity = CacheIdentity(
            accountId: account.id,
            address: address.raw,
            network: address.network,
            endpointFamilyIds: endpointConfiguration.value.families.map(\.id),
            policy: endpointConfiguration.value.policy,
            midgardURLs: endpointConfiguration.value.midgardURLs
        )
        if let wrapper = _wrapper, currentIdentity == identity {
            return wrapper
        }

        let kit = try ThorChainKit.Kit.instance(
            address: address,
            walletId: account.id,
            endpoints: endpointConfiguration.value
        )
        kit.start()
        subscribeToAutoEnable(kit: kit, address: address, account: account)
        let wrapper = ThorChainKitWrapper(thorChainKit: kit, signer: signer)
        _wrapper = wrapper
        currentIdentity = identity
        return wrapper
    }

    /// Auto-enable of held denoms (TCY, secured assets, …), mirroring TonKitManager's
    /// dual pattern: a one-shot balances pass for restore, then tx-driven enabling.
    /// Re-subscription is free: a new kit (endpoint or account switch) passes here again.
    private func subscribeToAutoEnable(kit: ThorChainKit.Kit, address: ThorChainKit.Address, account: Account) {
        guard let restoreStateManager else { return }

        let blockchainType = blockchainType
        let restoreState = restoreStateManager.restoreState(account: account, blockchainType: blockchainType)

        if restoreState.shouldRestore || account.watchAccount, !restoreState.initialRestored {
            balanceCancellable = kit.accountStatePublisher
                .sink { [weak self] accountState in
                    guard let balances = accountState?.balances, !balances.isEmpty else { return }

                    self?.handle(denoms: balances.filter { $0.value > 0 }.map(\.key), account: account)

                    restoreStateManager.setInitialRestored(account: account, blockchainType: blockchainType)

                    self?.balanceCancellable?.cancel()
                    self?.balanceCancellable = nil
                }
        }

        // allTransactionsPublisher emits only unprocessed transactions, so a manually
        // disabled token is not re-enabled by unchanged history.
        transactionsCancellable = kit.allTransactionsPublisher
            .sink { [weak self] transactions, initial in
                self?.handle(transactions: transactions, initial: initial, address: address, account: account)
            }
    }

    private func handle(transactions: [ThorChainKit.Transaction], initial: Bool, address: ThorChainKit.Address, account: Account) {
        if initial, account.origin == .restored, !account.watchAccount,
           let restoreStateManager, !restoreStateManager.shouldRestore(account: account, blockchainType: blockchainType)
        {
            return
        }

        let denoms = Self.incomingDenoms(transactions: transactions, address: address.raw, chain: network.chain)

        handle(denoms: Array(denoms), account: account)
    }

    private func handle(denoms: [ThorChainKit.Denom], account: Account) {
        guard let marketKit, let walletManager, autoEnableTokensOnReceive else {
            return
        }

        let queries = Self.autoEnableQueries(
            denoms: denoms,
            nativeDenom: network.nativeDenom,
            existingTokenTypeIds: walletManager.activeWallets.map(\.token.type.id),
            blockchainType: blockchainType
        )

        guard !queries.isEmpty, let tokens = try? marketKit.tokens(queries: queries), !tokens.isEmpty else {
            return
        }

        let enabledWallets = tokens.map { token in
            EnabledWallet(
                tokenQueryId: token.tokenQuery.id,
                accountId: account.id,
                coinName: token.coin.name,
                coinCode: token.coin.code,
                tokenDecimals: token.decimals
            )
        }

        walletManager.save(enabledWallets: enabledWallets)
    }

    static func incomingDenoms(transactions: [ThorChainKit.Transaction], address: String, chain: ThorChainKit.Network.Chain) -> Set<ThorChainKit.Denom> {
        var denoms = Set<ThorChainKit.Denom>()

        for transaction in transactions {
            for transfer in transaction.incoming where transfer.address == address {
                guard let asset = try? chain.asset(for: transfer.asset),
                      let denom = try? ThorChainKit.Denom(rawValue: chain.denom(for: asset))
                else { continue }
                denoms.insert(denom)
            }
        }

        return denoms
    }

    static func autoEnableQueries(denoms: [ThorChainKit.Denom], nativeDenom: ThorChainKit.Denom, existingTokenTypeIds: [String], blockchainType: BlockchainType) -> [TokenQuery] {
        denoms
            .filter { $0 != nativeDenom }
            .map { TokenQuery(blockchainType: blockchainType, tokenType: .thorChainAsset(denom: $0.rawValue)) }
            .filter { !existingTokenTypeIds.contains($0.tokenType.id) }
    }

    private var blockchainType: BlockchainType {
        network.chain == .maya ? .mayaChain : .thorChain
    }

    private func validate(endpointConfiguration: ThorChainEndpointConfiguration) throws {
        for family in endpointConfiguration.value.families {
            for url in [family.cosmosRestURL, family.cometBftURL] {
                guard url.scheme?.lowercased() == "https",
                      let host = url.host,
                      endpointConfiguration.approvedMainnetHosts.contains(host)
                else {
                    throw ThorChainKitManagerError.unapprovedEndpointHost(url.host ?? "")
                }
            }
        }
        for url in endpointConfiguration.value.midgardURLs {
            guard url.scheme?.lowercased() == "https",
                  let host = url.host,
                  endpointConfiguration.approvedMainnetHosts.contains(host)
            else {
                throw ThorChainKitManagerError.unapprovedEndpointHost(url.host ?? "")
            }
        }
    }

    private struct CacheIdentity: Equatable {
        let accountId: String
        let address: String
        let network: ThorChainKit.Network
        let endpointFamilyIds: [String]
        let policy: ThorChainKit.EndpointPolicy
        let midgardURLs: [URL]
    }
}

extension ThorChainKitManager {
    /// The account's address on the manager's network: of the stored public key, or the watched address of that network. The
    /// secret is not read.
    func address(account: Account) throws -> ThorChainKit.Address {
        if let watchedAddress = try watchedAddress(account: account) {
            return watchedAddress
        }

        return try address(signingKey: signingKey(account: account))
    }

    private func watchedAddress(account: Account) throws -> ThorChainKit.Address? {
        switch (account.type, network.chain) {
        case let (.thorChainAddress(address), .thor), let (.mayaChainAddress(address), .maya):
            return try ThorChainKit.Address(address, network: network)
        default:
            return nil
        }
    }

    private func address(signingKey: SigningKey) throws -> ThorChainKit.Address {
        try ThorChainKit.AccountAddressFactory.address(compressedPublicKey: signingKey.publicKey, network: network)
    }

    /// The key the account signs with and its stored public key. Throws for an account that cannot sign on the network, and
    /// when the public key is not stored yet.
    private func signingKey(account: Account) throws -> SigningKey {
        guard let key = ThorChainKeyRefs.key(accountType: account.type) else {
            throw AdapterError.unsupportedAccount
        }

        return try signingKeyProvider(account, key)
    }
}

enum ThorChainKitManagerError: Error, Equatable {
    case unapprovedEndpointHost(String)
}
