import Foundation
import HsToolKit
import MarketKit
import RxSwift
import WalletCore
import ZanoKit

class ZanoKitManager {
    private let restoreSettingsManager: RestoreSettingsManager
    private let walletManager: WalletManager
    private let zanoNodeManager: ZanoNodeManager
    private let autoEnableTokensOnReceive: Bool
    private let logger: Logger
    private let reachabilityManager: ReachabilityManager
    let appLabel: String

    // `stateLock` guards `_kit`, `_currentAccount` and `generation`: the adapters, the delegate queue and the plugin
    // read them from different threads. `creationLock` serialises `_kit(account:)`, so two builds never run at once;
    // `recreateKit()` stops the kit it replaces, and the library runs one kit at a time (a new kit's start waits until
    // the old one has stopped). It is taken before `stateLock`, never while `stateLock` is held.
    private let stateLock = NSLock()
    private let creationLock = NSLock()
    private weak var _kit: ZanoKit.Kit?
    private var _currentAccount: Account?
    /// Incremented by `recreateKit()`. `AdapterManager` calls it, then creates the adapters again, in one block on the
    /// queue adapters are created on, so a build normally never overlaps it. If one does (a kit asked for off that
    /// queue), the kit was built for the previous node: it is dropped without being started, and built again.
    private var generation = 0
    /// Builds tried in one `_kit(account:)` call before giving up while the node keeps changing.
    private static let maxKitBuildAttempts = 3

    var currentAccount: Account? {
        stateLock.withLock { _currentAccount }
    }

    let balancesSubject = PublishSubject<[BalanceInfo]>()
    let transactionsSubject = PublishSubject<[TransactionInfo]>()
    let walletStateSubject = PublishSubject<WalletState>()
    let assetsSubject = PublishSubject<[AssetInfo]>()

    private let queue: DispatchQueue

    init(
        restoreSettingsManager: RestoreSettingsManager, walletManager: WalletManager, zanoNodeManager: ZanoNodeManager, appLabel: String,
        autoEnableTokensOnReceive: Bool, logger: Logger, reachabilityManager: ReachabilityManager
    ) {
        self.restoreSettingsManager = restoreSettingsManager
        self.walletManager = walletManager
        self.zanoNodeManager = zanoNodeManager
        self.appLabel = appLabel
        self.autoEnableTokensOnReceive = autoEnableTokensOnReceive
        self.logger = logger
        self.reachabilityManager = reachabilityManager
        queue = DispatchQueue(label: "\(appLabel).zano-kit-manager", qos: .userInitiated)
    }

    private func _kit(account: Account) throws -> ZanoKit.Kit {
        creationLock.lock()
        defer { creationLock.unlock() }

        let existing: ZanoKit.Kit? = stateLock.withLock {
            guard let _kit, let _currentAccount, _currentAccount == account else {
                return nil
            }
            return _kit
        }

        if let existing {
            return existing
        }

        for _ in 0 ..< Self.maxKitBuildAttempts {
            let startGeneration = stateLock.withLock { generation }
            let kit = try buildKit(account: account)
            // Set before the kit can be stored: a kit dropped below is never started, so it never calls back.
            kit.delegate = self

            let stored = stateLock.withLock {
                guard generation == startGeneration else {
                    return false
                }

                _kit = kit
                _currentAccount = account
                // Under the lock, as the kit's other lifecycle calls (see `restartKit()`): the start is queued on the
                // kit's lifecycle queue before any stop a later `recreateKit()` queues. `start()` only queues it.
                kit.start()
                return true
            }

            // Built for a node that is no longer selected: never started or handed out. It goes away at the end of
            // this pass, before the next build opens the same wallet.
            guard stored else {
                continue
            }

            return kit
        }

        // The node kept changing: no kit now. Each change queued a recreation, which always ends in an adapter pass.
        throw KitManagerError.nodeChanged
    }

    private func buildKit(account: Account) throws -> ZanoKit.Kit {
        let restoreSettings = restoreSettingsManager.settings(accountId: account.id, blockchainType: .zano)

        switch account.type {
        case let .mnemonic(words, passphrase, _):
            let creationDate = RestoreHeight.getDate(height: Int64(restoreSettings.birthdayHeight ?? 0))
            // A date before 1970 (a calendar the kit did not expect) or not finite would trap the conversion.
            let seconds = creationDate.timeIntervalSince1970
            let creationTimestamp = seconds.isFinite ? UInt64(min(max(0, seconds), Double(UInt32.max))) : 0
            let kitLogger = logger.scoped(with: "ZanoKit")

            return try ZanoKit.Kit(
                wallet: .bip39(seed: words, passphrase: passphrase, creationTimestamp: creationTimestamp),
                walletId: account.id,
                daemonAddress: zanoNodeManager.node(blockchainType: .zano).url.absoluteString,
                networkType: ZanoAdapter.networkType,
                reachabilityManager: reachabilityManager,
                logger: kitLogger,
                zanoCoreLogLevel: -1
            )

        default:
            throw AdapterError.unsupportedAccount
        }
    }

    private func handle(assets: [AssetInfo]) {
        let (kit, currentAccount) = stateLock.withLock { (_kit, _currentAccount) }
        guard autoEnableTokensOnReceive, let currentAccount else { return }

        // Whitelisted assets all report through getbalance, including ones the wallet never
        // held - mirror EVM token auto-detection and only enable assets with a balance.
        let nonNativeAssets = assets.filter { asset in
            guard !asset.isNative, let balance = kit?.balance(forAssetId: asset.assetId) else { return false }
            return balance.total > 0 || balance.awaitingIn > 0
        }
        guard !nonNativeAssets.isEmpty else { return }

        let existingWallets = walletManager.activeWallets
        let existingTokenTypes = Set(existingWallets.map(\.token.type))

        let newAssets = nonNativeAssets.filter { !existingTokenTypes.contains(.zanoAsset(id: $0.assetId)) }
        guard !newAssets.isEmpty else { return }

        let enabledWallets = newAssets.map { asset in
            EnabledWallet(
                tokenQueryId: TokenQuery(blockchainType: .zano, tokenType: .zanoAsset(id: asset.assetId)).id,
                accountId: currentAccount.id,
                coinName: asset.fullName,
                coinCode: asset.ticker,
                tokenDecimals: asset.decimalPoint
            )
        }

        walletManager.save(enabledWallets: enabledWallets)
    }
}

extension ZanoKitManager {
    /// Not a failure: `AdapterManager` queued a recreation for the node change, which ends in an adapter pass.
    enum KitManagerError: Error {
        case nodeChanged
    }

    var kit: ZanoKit.Kit? {
        stateLock.withLock { _kit }
    }

    func kit(account: Account) throws -> ZanoKit.Kit {
        try _kit(account: account)
    }

    /// Refreshes the current kit; false when there is none. Under `stateLock`, so a recreation's stop of this kit is
    /// always queued after it, never before. `refresh()` only queues on the kit's own lifecycle queue.
    func refreshKit() -> Bool {
        stateLock.withLock {
            guard let _kit else {
                return false
            }

            _kit.refresh()
            return true
        }
    }

    /// Restarts the current kit; false when there is none. Under `stateLock` for the same reason: a restart queued
    /// after a recreation's stop would open the replaced kit again. `restart()` only queues, too.
    func restartKit() -> Bool {
        stateLock.withLock {
            guard let _kit else {
                return false
            }

            _kit.restart()
            return true
        }
    }

    /// The old kit is stopped, not only dropped: its adapters may still hold it, and it would keep the library's
    /// single running slot, so the new kit's start would wait behind it. `stop()` only queues the stop on the kit's
    /// own lifecycle queue, and is a no-op for a kit not started or already stopped.
    func recreateKit() {
        let oldKit: ZanoKit.Kit? = stateLock.withLock {
            generation += 1
            let kit = _kit
            kit?.delegate = nil
            _kit = nil
            return kit
        }

        oldKit?.stop()
    }
}

extension ZanoKitManager: ZanoKitDelegate {
    func assetsDidChange(assets: [AssetInfo]) {
        queue.async {
            self.assetsSubject.onNext(assets)
            self.handle(assets: assets)
        }
    }

    func balancesDidChange(balances: [BalanceInfo]) {
        queue.async {
            self.balancesSubject.onNext(balances)
            // Balances can arrive after the asset list; re-run auto-enable with them in place
            self.handle(assets: self.kit?.assets ?? [])
        }
    }

    func transactionsDidChange(transactions: [TransactionInfo]) {
        queue.async {
            self.transactionsSubject.onNext(transactions)
        }
    }

    func walletStateDidChange(state: WalletState) {
        queue.async {
            self.walletStateSubject.onNext(state)
        }
    }
}
