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
    private var addedAssetCancellable: AnyCancellable?

    private weak var _stellarKit: StellarKit.Kit?
    private var currentAccount: WalletCore.Account?

    private let queue: DispatchQueue

    init(restoreStateManager: RestoreStateManager, walletManager: WalletManager, appLabel: String, autoEnableTokensOnReceive: Bool) {
        self.restoreStateManager = restoreStateManager
        self.walletManager = walletManager
        self.autoEnableTokensOnReceive = autoEnableTokensOnReceive
        queue = DispatchQueue(label: "\(appLabel).stellar-kit-manager", qos: .userInitiated)
    }

    private func _stellarKit(account: WalletCore.Account) throws -> StellarKit.Kit {
        if let _stellarKit, let currentAccount, currentAccount == account {
            return _stellarKit
        }

        let accountId = try Self.accountId(accountType: account.type)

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
    static func keyPair(accountType: AccountType) throws -> KeyPair {
        switch accountType {
        case let .mnemonic(words, salt, _):
            return try WalletUtils.createKeyPair(mnemonic: words.joined(separator: " "), passphrase: salt, index: 0)
        case let .stellarSecretKey(secretSeed):
            return try KeyPair(secretSeed: secretSeed)
        default:
            throw AdapterError.unsupportedAccount
        }
    }

    /// The secret seed the Private Keys screen shows; nil for an account that holds none.
    static func secretSeed(accountType: AccountType) -> String? {
        switch accountType {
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

    static func accountId(accountType: AccountType) throws -> String {
        switch accountType {
        case .mnemonic:
            let keyPair = try Self.keyPair(accountType: accountType)
            return keyPair.accountId
        case let .stellarSecretKey(secretSeed):
            let keyPair = try KeyPair(secretSeed: secretSeed)
            return keyPair.accountId
        case let .stellarAccount(_accountId):
            return _accountId
        default:
            throw AdapterError.unsupportedAccount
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
