import Foundation
import MarketKit
import RxSwift

public class WalletStorage {
    private let marketKit: MarketKit.Kit
    private let storage: EnabledWalletStorage
    private let registry: BlockchainRegistry?

    /// With a `registry`, an enabled wallet of a blockchain it does not describe is skipped (its row is kept);
    /// with nil, every wallet loads.
    public init(marketKit: MarketKit.Kit, storage: EnabledWalletStorage, registry: BlockchainRegistry? = nil) {
        self.marketKit = marketKit
        self.storage = storage
        self.registry = registry
    }

    static func isRegistered(_ tokenQuery: TokenQuery, registry: BlockchainRegistry?) -> Bool {
        guard let registry else {
            return true
        }

        return registry.descriptor(for: tokenQuery.blockchainType) != nil
    }

    private func enabledWallet(wallet: Wallet) -> EnabledWallet {
        EnabledWallet(
            tokenQueryId: wallet.token.tokenQuery.id,
            accountId: wallet.account.id,
            coinName: wallet.coin.name,
            coinCode: wallet.coin.code,
            coinImage: wallet.coin.image,
            tokenDecimals: wallet.token.decimals
        )
    }
}

extension WalletStorage {
    func wallets(account: Account) throws -> [Wallet] {
        let enabledWallets = try storage.enabledWallets(accountId: account.id).filter { enabledWallet in
            TokenQuery(id: enabledWallet.tokenQueryId).map { Self.isRegistered($0, registry: registry) } ?? true
        }

        let queries = enabledWallets.compactMap { TokenQuery(id: $0.tokenQueryId) }
        let tokens = try marketKit.tokens(queries: queries)

        let blockchainUids = queries.map(\.blockchainType.uid)
        let blockchains = try marketKit.blockchains(uids: blockchainUids)

        return enabledWallets.compactMap { enabledWallet in
            guard let tokenQuery = TokenQuery(id: enabledWallet.tokenQueryId) else {
                return nil
            }

            if let token = tokens.first(where: { $0.tokenQuery == tokenQuery }) {
                return Wallet(token: token, account: account)
            }

            if let coinName = enabledWallet.coinName, let coinCode = enabledWallet.coinCode, let tokenDecimals = enabledWallet.tokenDecimals,
               let blockchain = blockchains.first(where: { $0.uid == tokenQuery.blockchainType.uid })
            {
                let coinUid = tokenQuery.customCoinUid

                let token = Token(
                    coin: Coin(uid: coinUid, name: coinName, code: coinCode, image: enabledWallet.coinImage),
                    blockchain: blockchain,
                    type: tokenQuery.tokenType,
                    decimals: tokenDecimals
                )

                return Wallet(token: token, account: account)
            }

            return nil
        }
    }

    func handle(newWallets: [Wallet], deletedWallets: [Wallet]) {
        let newEnabledWallets = newWallets.map { enabledWallet(wallet: $0) }
        let deletedEnabledWallets = deletedWallets.map { enabledWallet(wallet: $0) }
        AccountStorage.withWrite {
            guard !PasscodeLockManager.invalidationPending else { return }
            try? storage.handle(newEnabledWallets: newEnabledWallets, deletedEnabledWallets: deletedEnabledWallets)
        }
    }

    func handle(newEnabledWallets: [EnabledWallet]) {
        AccountStorage.withWrite {
            guard !PasscodeLockManager.invalidationPending else { return }
            try? storage.handle(newEnabledWallets: newEnabledWallets, deletedEnabledWallets: [])
        }
    }

    func persist(newEnabledWallets: [EnabledWallet]) throws {
        try AccountStorage.withWrite {
            guard !PasscodeLockManager.invalidationPending else { throw CocoaError(.fileWriteNoPermission) }
            try storage.handle(newEnabledWallets: newEnabledWallets, deletedEnabledWallets: [])
        }
    }

    func clearWallets() throws {
        try storage.clear()
    }
}
