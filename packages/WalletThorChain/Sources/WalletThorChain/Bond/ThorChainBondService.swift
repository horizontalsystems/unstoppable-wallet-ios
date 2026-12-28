import Combine
import Foundation
import MarketKit
import ThorChainKit
import WalletCore

/// The bonding of one RUNE wallet, for the host's screens. Safe to call from any thread. The publishers emit on the kit's
/// queues, not on the main one.
public final class ThorChainBondService: @unchecked Sendable {
    public let token: Token
    /// RUNEBond's directory and the account's records there. Asking about an address tells RUNEBond that address, so the
    /// per-address calls are for the screens that show their result, while they are in front.
    public let runebond: RunebondProvider

    private let accountId: String
    private let adapter: ThorChainAdapter
    private let hiddenNodesStorage: ThorChainHiddenNodesStorage
    private let marketKit: MarketKit.Kit
    private let currencyManager: CurrencyManager

    init(
        wallet: Wallet, adapter: ThorChainAdapter, runebond: RunebondProvider, hiddenNodesStorage: ThorChainHiddenNodesStorage,
        marketKit: MarketKit.Kit, currencyManager: CurrencyManager
    ) {
        token = wallet.token
        accountId = wallet.account.id
        self.adapter = adapter
        self.runebond = runebond
        self.hiddenNodesStorage = hiddenNodesStorage
        self.marketKit = marketKit
        self.currencyManager = currencyManager
    }

    private var kit: ThorChainKit.Kit {
        adapter.thorChainKitWrapper.thorChainKit
    }
}

public extension ThorChainPlugin {
    /// nil unless `adapter` is of RUNE on THORChain: Maya and the other THORChain tokens are not bonded. Requires a
    /// bootstrapped plugin.
    func bondService(wallet: Wallet, adapter: IAdapter) -> ThorChainBondService? {
        guard let adapter = adapter as? ThorChainAdapter, adapter.bondingSupported else {
            return nil
        }

        return makeBondService(wallet: wallet, adapter: adapter)
    }
}

public extension ThorChainBondService {
    var receiveAddress: String {
        kit.address.raw
    }

    /// False for a watch account: it sees its bonds, but has no key to sign with.
    var canSign: Bool {
        adapter.thorChainKitWrapper.canSign
    }

    var bonds: [ThorChainBond] {
        adapter.bonds
    }

    /// False while the nodes that list the account have never been read, see `ThorChainBondAmounts.total`.
    var bondsKnown: Bool {
        kit.bondsKnown
    }

    var bondsPublisher: AnyPublisher<[ThorChainBond], Never> {
        kit.bondsPublisher.map { [adapter] in adapter.bonds($0) }.eraseToAnyPublisher()
    }

    var bondsKnownPublisher: AnyPublisher<Bool, Never> {
        kit.bondsKnownPublisher
    }

    /// Spendable RUNE, without what is bonded.
    var availableBalance: Decimal {
        adapter.availableBalance
    }

    var fee: Decimal {
        adapter.fee
    }

    var balancePublisher: AnyPublisher<Void, Never> {
        kit.accountStatePublisher.map { _ in () }.merge(with: kit.bondsPublisher.map { _ in () }).eraseToAnyPublisher()
    }

    /// Emits when the account's history changed: a sent transaction was added, confirmed or failed.
    var transactionsPublisher: AnyPublisher<Void, Never> {
        kit.transactionsPublisher.map { _ in () }.eraseToAnyPublisher()
    }

    /// Also has the list of the nodes the account can bond to read again, which the kit otherwise asks for now and then.
    func refresh() {
        kit.refresh()
    }

    var baseCurrency: Currency {
        currencyManager.baseCurrency
    }

    /// The price of RUNE in `baseCurrency`; nil when unknown.
    var coinPrice: CoinPrice? {
        marketKit.freshCoinPrice(coinUid: token.coin.uid, currencyCode: currencyManager.baseCurrency.code)
    }

    var coinPricePublisher: AnyPublisher<CoinPrice, Never> {
        marketKit.freshCoinPricePublisher(coinUid: token.coin.uid, currencyCode: currencyManager.baseCurrency.code)
    }

    /// nil when the address is not a node.
    func node(address: String) async throws -> ThorChainNode? {
        try await adapter.bondNode(address: address)
    }

    /// The address in its canonical form; nil when it is not a THORChain address.
    func validNodeAddress(_ string: String) -> String? {
        try? ThorChainKit.Address(string, network: kit.network).raw
    }

    /// True while a bond or an unbond the account sent to the node is neither confirmed nor failed.
    /// Also when the account's history cannot be read.
    internal func mayHaveUnsettledBond(nodeAddress: String) async -> Bool {
        adapter.mayHaveUnsettledBond(nodeAddress: nodeAddress)
    }

    var hiddenNodes: Set<String> {
        get { hiddenNodesStorage.nodes(accountId: accountId) }
        set { hiddenNodesStorage.set(nodes: newValue, accountId: accountId) }
    }

    /// The account's whitelist requests, newest first, with those it sent that RUNEBond does not report yet.
    func whitelistRequests(refresh: Bool) async throws -> [WhitelistRequest] {
        try await runebond.whitelistRequests(address: receiveAddress, sent: adapter.sentWhitelistRequests(), refresh: refresh)
    }

    /// Whether a request to the node may still be answered, see `WhitelistRequestRules.isPending`.
    func hasPendingWhitelistRequest(nodeAddress: String, refresh: Bool) async throws -> Bool {
        try await adapter.hasPendingWhitelistRequest(nodeAddress: nodeAddress, runebond: runebond, refresh: refresh)
    }

    func rewards(refresh: Bool) async throws -> RunebondRewards {
        try await runebond.rewards(address: receiveAddress, refresh: refresh)
    }

    /// nil when the intended bond is not a positive whole number of base units. The recipient is not part of the config:
    /// it is RUNEBond's fixed address.
    func whitelistRequestSendData(nodeAddress: String, intendedBond: Decimal, config: RunebondConfig) -> SendData? {
        guard config.minAmount > 0, config.minAmount <= RunebondConfig.maxRequestAmount,
              let memo = WhitelistRequestRules.memo(amount: intendedBond, nodeAddress: nodeAddress, providerAddress: receiveAddress, decimals: token.decimals)
        else {
            return nil
        }

        return .chain(ThorChainBondSendPayload(token: token, kind: .whitelistRequest(nodeAddress: nodeAddress, memo: memo, cost: config.minAmount)))
    }
}
