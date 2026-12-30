import GRDB
import HdWalletKit
import HsToolKit
import MarketKit

/// The shared services and generic app values a plugin may depend on. Chain-specific configuration is not here:
/// the app's registry file gives it to a plugin through the plugin's initializer. The context gives access to
/// accounts (`accountManager`), and so to their seed material: a plugin handles it under `docs/CRYPTO_GUIDELINES.md`.
public final class PluginContext {
    public let marketKit: MarketKit.Kit
    public let walletManager: WalletManager
    public let coinManager: CoinManager
    public let accountManager: AccountManager
    public let restoreStateManager: RestoreStateManager
    public let restoreSettingsManager: RestoreSettingsManager
    public let testNetManager: TestNetManager
    public let blockchainSettingsStorage: BlockchainSettingsStorage
    public let spamWrapper: SpamWrapper
    public let autoEnableTokensOnReceive: Bool
    /// The app's label, used by kits to name their on-disk data.
    public let appLabel: String
    /// The app database. A plugin reads and writes only the tables it owns (created by its own storage types).
    public let dbPool: DatabasePool
    public let networkManager: NetworkManager
    /// The app-wide user defaults key space. A plugin's keys must carry its plugin id as a prefix, except the legacy keys
    /// a chain kept from before its extraction: Zcash's `z_cash_always_pending_rewind`, and its read of core's
    /// `emulate-zcash-migration`, which core still writes.
    public let userDefaultsStorage: UserDefaultsStorage
    /// Records are persisted in the app database. A plugin must never log account secrets, signer or key material,
    /// or raw transaction payloads.
    public let logger: Logger
    public let reachabilityManager: ReachabilityManager
    public let balanceHiddenManager: BalanceHiddenManager
    public let currencyManager: CurrencyManager
    /// Signs with the keys of an account without handing them out.
    public let signerProvider: any ISignerProvider
    /// The stored public keys of the accounts, which a plugin declares through `SigningCapability`.
    public let accountPublicKeys: AccountPublicKeyManager
    /// The raw secret, for a kit that signs inside its own native wallet.
    public let secretExporter: any IAccountSecretExporter

    private let signingKeys: AccountSigningKeys

    private weak var attachedAdapterManager: AdapterManager?
    private weak var attachedAppManager: AppManager?
    private weak var attachedBackgroundTaskManager: BackgroundTaskManager?

    init(
        marketKit: MarketKit.Kit, walletManager: WalletManager, coinManager: CoinManager, accountManager: AccountManager, restoreStateManager: RestoreStateManager,
        restoreSettingsManager: RestoreSettingsManager, testNetManager: TestNetManager, blockchainSettingsStorage: BlockchainSettingsStorage,
        spamWrapper: SpamWrapper, autoEnableTokensOnReceive: Bool, appLabel: String, dbPool: DatabasePool, networkManager: NetworkManager,
        userDefaultsStorage: UserDefaultsStorage, logger: Logger, reachabilityManager: ReachabilityManager, balanceHiddenManager: BalanceHiddenManager,
        currencyManager: CurrencyManager, signerProvider: any ISignerProvider, accountPublicKeys: AccountPublicKeyManager,
        secretExporter: any IAccountSecretExporter, signingKeys: AccountSigningKeys
    ) {
        self.marketKit = marketKit
        self.walletManager = walletManager
        self.coinManager = coinManager
        self.accountManager = accountManager
        self.restoreStateManager = restoreStateManager
        self.restoreSettingsManager = restoreSettingsManager
        self.testNetManager = testNetManager
        self.blockchainSettingsStorage = blockchainSettingsStorage
        self.spamWrapper = spamWrapper
        self.autoEnableTokensOnReceive = autoEnableTokensOnReceive
        self.appLabel = appLabel
        self.dbPool = dbPool
        self.networkManager = networkManager
        self.userDefaultsStorage = userDefaultsStorage
        self.logger = logger
        self.reachabilityManager = reachabilityManager
        self.balanceHiddenManager = balanceHiddenManager
        self.currencyManager = currencyManager
        self.signerProvider = signerProvider
        self.accountPublicKeys = accountPublicKeys
        self.secretExporter = secretExporter
        self.signingKeys = signingKeys
    }

    /// The key an account signs with on a chain of the plugin, and its stored public key, which the address of the kit comes
    /// from. `key` is the one the plugin declares through `SigningCapability`, so that the signer checks each signature
    /// against the stored public key.
    ///
    /// Throws when the account has no signer, when the public key is not stored yet or its stored value is not a valid key,
    /// or when the stored key could not be looked up. Except for an account without a signer, the plugin has nothing more
    /// to do: a missing key is read from the signer, the adapter manager creates the missing adapters of the chain once
    /// the key is stored, and tries again by itself after any failure, as it does for the EVM chains
    /// (`AdapterManager.handleMissingSigningKey`). Safe to call from any thread.
    public func signingKey(account: Account, key: KeyRef, blockchainType: BlockchainType) throws -> SigningKey {
        try waitingForStoredKey(accountId: account.id, blockchainType: blockchainType) { onStored in
            try signingKeys.signingKey(account: account, key: key, blockchainUid: blockchainType.uid, onStored: onStored)
        }
    }

    /// The account-level extended public key a chain package builds its kit from; `key` is one of `CoreKeyRefs`. Throws when it
    /// is not stored; it is then read from the signer, and the adapters of the chain are created once it is stored, as for
    /// `signingKey(account:key:blockchainType:)`. Safe to call from any thread.
    public func extendedPublicKey(account: Account, key: KeyRef, blockchainType: BlockchainType) throws -> HDPublicKey {
        try waitingForStoredKey(accountId: account.id, blockchainType: blockchainType) { onStored in
            try signingKeys.extendedPublicKey(account: account, key: key, blockchainUid: blockchainType.uid, onStored: onStored)
        }
    }

    /// Reads and stores an extended public key outside any user action, such as that of the next HD account of a running kit.
    /// `nil` when it could not be read now; a secret source that needs the user parks the read. Safe to call from any thread.
    public func loadExtendedPublicKey(account: Account, key: KeyRef, blockchainType: BlockchainType) async -> HDPublicKey? {
        await signingKeys.loadExtendedPublicKey(account: account, key: key, blockchainUid: blockchainType.uid)
    }

    /// Tells the adapter manager about a key that `lookUp` does not find: at once, to schedule the retries, and once it is stored.
    private func waitingForStoredKey<T>(accountId: String, blockchainType: BlockchainType, lookUp: (@escaping @Sendable () -> Void) throws -> T) throws -> T {
        do {
            return try lookUp { [weak self] in
                self?.attachedAdapterManager?.handleStoredPublicKey(blockchainType: blockchainType, accountId: accountId)
            }
        } catch AccountSigningKeys.KeyError.noSigner {
            throw AccountSigningKeys.KeyError.noSigner
        } catch {
            attachedAdapterManager?.handleMissingSigningKey(blockchainType: blockchainType, accountId: accountId)
            throw error
        }
    }

    /// Not available inside `bootstrap(context:)`: `Core` creates the adapter manager after the plugins are
    /// bootstrapped. A plugin keeps the context and reads this later.
    public var adapterManager: AdapterManager {
        guard let attachedAdapterManager else {
            preconditionFailure("adapterManager is not attached yet, or Core was released")
        }
        return attachedAdapterManager
    }

    /// Not available inside `bootstrap(context:)`: `Core` creates the app manager after the plugins are bootstrapped.
    /// A plugin keeps the context and reads this later.
    public var appManager: AppManager {
        guard let attachedAppManager else {
            preconditionFailure("appManager is not attached yet, or Core was released")
        }
        return attachedAppManager
    }

    /// Not available inside `bootstrap(context:)`: `Core` creates the background task manager after the plugins are
    /// bootstrapped. A plugin keeps the context and reads this later.
    public var backgroundTaskManager: BackgroundTaskManager {
        guard let attachedBackgroundTaskManager else {
            preconditionFailure("backgroundTaskManager is not attached yet, or Core was released")
        }
        return attachedBackgroundTaskManager
    }

    /// Called once by `Core.init` on the launch thread, before `Core.instance` is set; the context is read-only afterwards.
    func attach(adapterManager: AdapterManager) {
        assert(attachedAdapterManager == nil, "attach(adapterManager:) called twice")
        attachedAdapterManager = adapterManager
    }

    /// Called once by `Core.init` on the launch thread, after `attach(adapterManager:)` and before `Core.instance` is set.
    func attach(appManager: AppManager, backgroundTaskManager: BackgroundTaskManager) {
        assert(attachedAppManager == nil, "attach(appManager:backgroundTaskManager:) called twice")
        attachedAppManager = appManager
        attachedBackgroundTaskManager = backgroundTaskManager
    }
}
