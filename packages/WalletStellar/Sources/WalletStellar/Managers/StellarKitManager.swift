import Combine
import Foundation
import MarketKit
import StellarKit
import stellarsdk
import WalletCore

class StellarKitManager {
    private let restoreStateManager: RestoreStateManager
    private let walletManager: WalletManager
    private let autoEnableTokensOnReceive: Bool
    private let signingKeyProvider: (WalletCore.Account, KeyRef) throws -> SigningKey
    private var addedAssetCancellable: AnyCancellable?

    private weak var _stellarKit: StellarKit.Kit?
    private var currentAccount: WalletCore.Account?

    private let queue: DispatchQueue

    init(
        restoreStateManager: RestoreStateManager, walletManager: WalletManager, appLabel: String, autoEnableTokensOnReceive: Bool,
        signingKeyProvider: @escaping (WalletCore.Account, KeyRef) throws -> SigningKey
    ) {
        self.restoreStateManager = restoreStateManager
        self.walletManager = walletManager
        self.autoEnableTokensOnReceive = autoEnableTokensOnReceive
        self.signingKeyProvider = signingKeyProvider
        queue = DispatchQueue(label: "\(appLabel).stellar-kit-manager", qos: .userInitiated)
    }

    private func _stellarKit(account: WalletCore.Account) throws -> StellarKit.Kit {
        if let _stellarKit, let currentAccount, currentAccount == account {
            return _stellarKit
        }

        let accountId = try accountId(account: account)

        let stellarKit = try StellarKit.Kit.instance(
            accountId: accountId,
            testNet: false,
            walletId: account.id,
            minLogLevel: .error
        )

        stellarKit.sync()
        stellarKit.startListener()

        _stellarKit = stellarKit
        currentAccount = account

        subscribe(stellarKit: stellarKit, account: account)

        return stellarKit
    }

    private func subscribe(stellarKit: StellarKit.Kit, account: WalletCore.Account) {
        addedAssetCancellable = stellarKit.addedAssetPublisher
            .sink { [weak self, restoreStateManager] assets in
                let restoreState = restoreStateManager.restoreState(account: account, blockchainType: .stellar)

                // print("RESTORE STATE: shouldRestore: \(restoreState.shouldRestore), initialRestored: \(restoreState.initialRestored)")

                restoreStateManager.setInitialRestored(account: account, blockchainType: .stellar)

                if !restoreState.initialRestored, !restoreState.shouldRestore, !account.watchAccount {
                    return
                }

                self?.handle(assets: assets, account: account)
            }
    }

    private func handle(assets: [StellarKit.Asset], account: WalletCore.Account) {
        // print("HANDLE ASSETS: \(assets.map(\.code))")

        guard autoEnableTokensOnReceive, !assets.isEmpty else {
            return
        }

        let existingWallets = walletManager.activeWallets
        let existingTokenTypes = existingWallets.map(\.token.type)
        let newAssets = assets.filter { !existingTokenTypes.contains($0.tokenType) }

        // print("NEW ASSETS: \(newAssets.map { $0.code })")

        guard !newAssets.isEmpty else {
            return
        }

        let enabledWallets = newAssets.map { asset in
            EnabledWallet(
                tokenQueryId: TokenQuery(blockchainType: .stellar, tokenType: asset.tokenType).id,
                accountId: account.id,
                coinName: asset.code,
                coinCode: asset.code,
                tokenDecimals: 7
            )
        }

        walletManager.save(enabledWallets: enabledWallets)
    }
}

extension StellarKitManager {
    var stellarKit: StellarKit.Kit? {
        queue.sync { _stellarKit }
    }

    func stellarKit(account: WalletCore.Account) throws -> StellarKit.Kit {
        try queue.sync { try _stellarKit(account: account) }
    }
}

extension StellarKitManager {
    /// The key the account signs with and its stored public key. Throws for an account that cannot sign on Stellar, and when
    /// the public key is not stored yet.
    func signingKey(account: WalletCore.Account) throws -> SigningKey {
        guard let key = StellarKeyRefs.key(accountType: account.type) else {
            throw AdapterError.unsupportedAccount
        }

        return try signingKeyProvider(account, key)
    }

    /// The Stellar account id (`G...`), from the stored public key; the secret is not read.
    func accountId(account: WalletCore.Account) throws -> String {
        if case let .stellarAccount(accountId) = account.type {
            return accountId
        }

        return try StellarKit.Kit.accountId(publicKey: signingKey(account: account).publicKey)
    }

    func signer(account: WalletCore.Account, purpose: SigningContext.Purpose = .transaction) throws -> StellarSignerAdapter {
        try StellarSignerAdapter(signingKey: signingKey(account: account), purpose: purpose)
    }
}

extension StellarKitManager {
    /// The secret seed the Private Keys screen shows; `nil` for a secret that has no Stellar key.
    static func secretSeed(secret: borrowing AccountSecret) -> String? {
        switch copy secret {
        case let .mnemonic(words, salt, _):
            guard let keyPair = try? WalletUtils.createKeyPair(mnemonic: words.joined(separator: " "), passphrase: salt, index: 0) else {
                return nil
            }
            return keyPair.secretSeed
        case let .stellarSecretKey(secretSeed):
            return secretSeed
        default:
            return nil
        }
    }
}

extension StellarKit.Asset {
    var tokenType: TokenType {
        switch self {
        case .native: return .native
        case let .asset(code, issuer): return .stellar(code: code, issuer: issuer)
        }
    }
}

extension TokenType {
    /// The Stellar asset of a Stellar token type; nil for any other type.
    var stellarAsset: StellarKit.Asset? {
        switch self {
        case .native: return .native
        case let .stellar(code, issuer): return .asset(code: code, issuer: issuer)
        default: return nil
        }
    }
}
