import Combine
import MarketKit

/// Supplies the balance and transactions adapters of the plugin's blockchains.
///
/// - `adapter(wallet:)` and `transactionsAdapter(source:walletAdapter:)` are called on background queues
///   (`AdapterManager`'s and `TransactionAdapterManager`'s init queues) and must be thread-safe.
/// - A `nil` result is final for that wallet or source: the caller does not fall back to its legacy switch.
/// - `adaptersInvalidated` emits the blockchain type whose adapters must be recreated, and may emit on any thread,
///   but never from inside the plugin's own serial queues or locks.
/// - The refresh members are called on a background queue by `AdapterManager`.
public protocol AdapterCapability: BlockchainPlugin {
    func adapter(wallet: Wallet) -> IAdapter?
    func transactionsAdapter(source: TransactionSource, walletAdapter: IAdapter) -> ITransactionsAdapter?
    var adaptersInvalidated: AnyPublisher<BlockchainType, Never> { get }

    /// Refreshes the plugin's kits when the app refreshes everything (on foreground, on pull to refresh),
    /// after every adapter's own `refresh()`.
    func refreshAll()
    /// Refreshes one wallet when the user asks for it. `adapter` is the wallet's adapter, nil when it has none.
    func refresh(wallet: Wallet, adapter: IAdapter?)
    /// Called before the adapters of `blockchainType` are recreated, so a kit shared by them can be rebuilt first.
    /// Called whatever `recreatesAdapter(wallet:)` returns.
    func prepareAdapterRecreation(blockchainType: BlockchainType)
    /// Whether the wallet's adapter is recreated when `adaptersInvalidated` emits its blockchain or
    /// `AdapterManager.recreateAdapter(blockchainType:)` is called; the others keep running. Defaults to true. Pure,
    /// called on a background queue of `AdapterManager`.
    ///
    /// The answer must depend only on the wallet, not on settings that can change: it is asked several times in one pass.
    /// `prepareAdapterRecreation(blockchainType:)` is called first whatever this returns, so a plugin whose adapters share
    /// a kit must not keep some of them.
    func recreatesAdapter(wallet: Wallet) -> Bool
}

public extension AdapterCapability {
    func refreshAll() {}

    /// Refreshes the wallet's adapter, as for a chain without a plugin.
    func refresh(wallet _: Wallet, adapter: IAdapter?) {
        adapter?.refresh()
    }

    func prepareAdapterRecreation(blockchainType _: BlockchainType) {}

    func recreatesAdapter(wallet _: Wallet) -> Bool {
        true
    }
}
