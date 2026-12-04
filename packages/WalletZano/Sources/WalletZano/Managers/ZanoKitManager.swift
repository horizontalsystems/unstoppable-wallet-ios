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

    private weak var _kit: ZanoKit.Kit?
    private(set) var currentAccount: Account?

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
        if let _kit, let currentAccount, currentAccount == account {
            return _kit
        }

        let restoreSettings = restoreSettingsManager.settings(accountId: account.id, blockchainType: .zano)

        switch account.type {
        case let .mnemonic(words, passphrase, _):
            let creationDate = RestoreHeight.getDate(height: Int64(restoreSettings.birthdayHeight ?? 0))
            let creationTimestamp = UInt64(creationDate.timeIntervalSince1970)
            let kitLogger = logger.scoped(with: "ZanoKit")

            let kit = try ZanoKit.Kit(
                wallet: .bip39(seed: words, passphrase: passphrase, creationTimestamp: creationTimestamp),
                walletId: account.id,
                daemonAddress: zanoNodeManager.node(blockchainType: .zano).url.absoluteString,
                networkType: ZanoAdapter.networkType,
                reachabilityManager: reachabilityManager,
                logger: kitLogger,
                zanoCoreLogLevel: -1
            )
            kit.delegate = self

            _kit = kit
            currentAccount = account

            kit.start()

            return kit

        default:
            throw AdapterError.unsupportedAccount
        }
    }

    private func handle(assets: [AssetInfo]) {
        guard autoEnableTokensOnReceive, let currentAccount else { return }

        // Whitelisted assets all report through getbalance, including ones the wallet never
        // held - mirror EVM token auto-detection and only enable assets with a balance.
        let nonNativeAssets = assets.filter { asset in
            guard !asset.isNative, let balance = _kit?.balance(forAssetId: asset.assetId) else { return false }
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
    var kit: ZanoKit.Kit? {
        _kit
    }

    func kit(account: Account) throws -> ZanoKit.Kit {
        try _kit(account: account)
    }

    func recreateKit() {
        _kit = nil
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
            self.handle(assets: self._kit?.assets ?? [])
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
