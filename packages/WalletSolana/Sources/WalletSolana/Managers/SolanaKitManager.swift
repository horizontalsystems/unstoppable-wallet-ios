import Combine
import Foundation
import MarketKit
import SolanaKit
import WalletCore

class SolanaKitManager {
    private let rpcSourceManager: SolanaRpcSourceManager
    private let restoreStateManager: RestoreStateManager
    private let marketKit: MarketKit.Kit
    private let walletManager: WalletManager
    private let autoEnableTokensOnReceive: Bool
    private let signingKeyProvider: (Account, KeyRef) throws -> SigningKey

    private var tokenAccountCancellable: AnyCancellable?

    private weak var _solanaKit: SolanaKit.Kit?
    private var currentAccount: Account?
    private var _isWaitingForSigningKey = false

    private let queue: DispatchQueue

    init(
        rpcSourceManager: SolanaRpcSourceManager, restoreStateManager: RestoreStateManager, marketKit: MarketKit.Kit, walletManager: WalletManager, appLabel: String,
        autoEnableTokensOnReceive: Bool, signingKeyProvider: @escaping (Account, KeyRef) throws -> SigningKey
    ) {
        self.rpcSourceManager = rpcSourceManager
        self.restoreStateManager = restoreStateManager
        self.marketKit = marketKit
        self.walletManager = walletManager
        self.autoEnableTokensOnReceive = autoEnableTokensOnReceive
        self.signingKeyProvider = signingKeyProvider
        queue = DispatchQueue(label: "\(appLabel).solana-kit-manager", qos: .userInitiated)
    }

    private func _solanaKit(account: Account) throws -> SolanaKit.Kit {
        if let _solanaKit, let currentAccount, currentAccount == account {
            return _solanaKit
        }

        let addressString: String
        do {
            addressString = try address(account: account)
            _isWaitingForSigningKey = false
        } catch {
            _isWaitingForSigningKey = SolanaKeyRefs.key(accountType: account.type) != nil
            throw error
        }

        let kit = try SolanaKit.Kit.instance(
            address: addressString,
            rpcSource: rpcSourceManager.rpcSource,
            auth: nil,
            walletId: account.id,
            minLogLevel: .error
        )

        kit.start()

        _solanaKit = kit
        currentAccount = account

        subscribe(solanaKit: kit, account: account)

        return kit
    }

    private func subscribe(solanaKit: SolanaKit.Kit, account: Account) {
        tokenAccountCancellable = solanaKit.fungibleTokenAccountsPublisher
            .receive(on: DispatchQueue.global(qos: .userInitiated))
            .sink { [weak self, restoreStateManager] tokenAccounts in
                let restoreState = restoreStateManager.restoreState(account: account, blockchainType: .solana)

                restoreStateManager.setInitialRestored(account: account, blockchainType: .solana)

                if !restoreState.initialRestored, !restoreState.shouldRestore, !account.watchAccount {
                    return
                }

                // The publisher replays its storage-seeded snapshot on subscribe; on a fresh restore
                // that is empty and must not consume the one-shot pass — wait for the first real one
                // (the THORChain restore pass waits the same way).
                guard !tokenAccounts.isEmpty else {
                    return
                }

                self?.handle(tokenAccounts: tokenAccounts, account: account)

                self?.tokenAccountCancellable?.cancel()
                self?.tokenAccountCancellable = nil
            }
    }

    private func handle(tokenAccounts: [FullTokenAccount], account: Account) {
        guard autoEnableTokensOnReceive, !tokenAccounts.isEmpty else {
            return
        }

        let existingWallets = walletManager.activeWallets
        let existingTokenTypeIds = existingWallets.map(\.token.type.id)
        // Empty token accounts (closed positions, dust airdrops) are not worth a wallet row;
        // the EVM and THORChain restore passes filter by balance the same way.
        let newTokenAccounts = tokenAccounts.filter { fullAccount in
            let tokenType = TokenType.spl(address: fullAccount.tokenAccount.mintAddress)
            return !existingTokenTypeIds.contains(tokenType.id) && SplAdapter.balance(fullAccount: fullAccount) > 0
        }

        guard !newTokenAccounts.isEmpty else {
            return
        }

        let enabledWallets = newTokenAccounts.map { fullAccount in
            EnabledWallet(
                tokenQueryId: TokenQuery(blockchainType: .solana, tokenType: .spl(address: fullAccount.tokenAccount.mintAddress)).id,
                accountId: account.id,
                coinName: fullAccount.mintAccount.name,
                coinCode: fullAccount.mintAccount.symbol,
                tokenDecimals: fullAccount.mintAccount.decimals
            )
        }

        walletManager.save(enabledWallets: enabledWallets)
    }
}

extension SolanaKitManager {
    var solanaKit: SolanaKit.Kit? {
        queue.sync { _solanaKit }
    }

    func solanaKit(account: Account) throws -> SolanaKit.Kit {
        try queue.sync { try _solanaKit(account: account) }
    }
}

extension SolanaKitManager {
    /// Whether the last kit could not be created because the public key of its account is not stored: the adapters are
    /// created when it is, and tried again when the app comes to the foreground.
    var isWaitingForSigningKey: Bool {
        queue.sync { _isWaitingForSigningKey }
    }

    /// The key the account signs with and its stored public key. Throws for an account that cannot sign on Solana, and when
    /// the public key is not stored yet.
    func signingKey(account: Account) throws -> SigningKey {
        guard let key = SolanaKeyRefs.key(accountType: account.type) else {
            throw AdapterError.unsupportedAccount
        }

        return try signingKeyProvider(account, key)
    }

    /// From the stored public key; the secret is not read.
    func address(account: Account) throws -> String {
        if case let .solanaAddress(address) = account.type {
            return address
        }

        return try SolanaKit.Signer.address(publicKey: signingKey(account: account).publicKey).base58
    }

    func signer(account: Account, purpose: SigningContext.Purpose = .transaction) throws -> SolanaSignerAdapter {
        try SolanaSignerAdapter(signingKey: signingKey(account: account), purpose: purpose)
    }
}
